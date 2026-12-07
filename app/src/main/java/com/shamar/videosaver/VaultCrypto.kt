package com.shamar.videosaver

import android.content.Context
import android.media.MediaDataSource
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.File
import java.io.FilterInputStream
import java.io.InputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.math.BigInteger
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.CipherInputStream
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Encryption of the vault files. Every file is AES-256 (CTR) encrypted with one random file key; that key is itself
 * locked by a key kept inside the phone's secure hardware (Android Keystore), which can never be copied out.
 * A copied vault file is therefore unreadable anywhere else. CTR lets a video be read from any point, so
 * thumbnails and lengths are read without decrypting the whole file.
 *
 * File layout: "VDRO1" + 16 byte IV + encrypted bytes.
 */
object VaultCrypto {
    private val MAGIC = "VDRO1".toByteArray()
    private const val HEAD = 5 + 16
    private const val ALIAS = "vidro_vault_master"

    @Volatile private var cached: SecretKeySpec? = null

    private fun master(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build())
        return g.generateKey()
    }

    /** The file key: made once, stored only in its locked form. */
    @Synchronized private fun key(c: Context): SecretKeySpec {
        cached?.let { return it }
        val sp = c.getSharedPreferences("vault_key", Context.MODE_PRIVATE)
        val saved = sp.getString("k", null)
        val raw: ByteArray = if (saved != null) {
            val b = Base64.decode(saved, Base64.NO_WRAP)
            val ci = Cipher.getInstance("AES/GCM/NoPadding")
            ci.init(Cipher.DECRYPT_MODE, master(), GCMParameterSpec(128, b.copyOfRange(0, 12)))
            ci.doFinal(b, 12, b.size - 12)
        } else {
            val k = ByteArray(32).also { SecureRandom().nextBytes(it) }
            val ci = Cipher.getInstance("AES/GCM/NoPadding")
            ci.init(Cipher.ENCRYPT_MODE, master())
            val out = ci.iv + ci.doFinal(k)
            sp.edit().putString("k", Base64.encodeToString(out, Base64.NO_WRAP)).commit()
            k
        }
        return SecretKeySpec(raw, "AES").also { cached = it }
    }

    private fun ctr(c: Context, iv: ByteArray, mode: Int, offset: Long = 0): Cipher {
        // counter for the block that holds [offset]
        val block = offset / 16
        val ctrIv = BigInteger(1, iv).add(BigInteger.valueOf(block)).toByteArray().let { b ->
            val o = ByteArray(16)
            val n = minOf(16, b.size)
            System.arraycopy(b, b.size - n, o, 16 - n, n)
            o
        }
        val ci = Cipher.getInstance("AES/CTR/NoPadding")
        ci.init(mode, key(c), IvParameterSpec(ctrIv))
        val skip = (offset % 16).toInt()
        if (skip > 0) ci.update(ByteArray(skip))
        return ci
    }

    fun isEncrypted(f: File): Boolean = try {
        f.inputStream().use { s -> val b = ByteArray(5); s.read(b) == 5 && b.contentEquals(MAGIC) }
    } catch (e: Exception) { false }

    /** Writes [input] to [out] encrypted. */
    fun encrypt(c: Context, input: InputStream, out: File) {
        val iv = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val ci = ctr(c, iv, Cipher.ENCRYPT_MODE)
        out.outputStream().buffered(256 * 1024).use { o ->
            o.write(MAGIC); o.write(iv)
            val buf = ByteArray(256 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                ci.update(buf, 0, n)?.let { o.write(it) }
            }
            ci.doFinal()?.let { o.write(it) }
        }
    }

    /** The plain bytes of a vault file (older files that are not encrypted yet are read as they are). */
    fun open(c: Context, f: File): InputStream {
        if (!isEncrypted(f)) return f.inputStream()
        val s = f.inputStream().buffered(256 * 1024)
        val head = ByteArray(HEAD)
        var got = 0
        while (got < HEAD) { val n = s.read(head, got, HEAD - got); if (n < 0) break; got += n }
        return CipherInputStream(s, ctr(c, head.copyOfRange(5, HEAD), Cipher.DECRYPT_MODE))
    }

    fun decryptTo(c: Context, f: File, out: OutputStream) = open(c, f).use { it.copyTo(out, 256 * 1024) }

    fun plainSize(f: File): Long = if (isEncrypted(f)) f.length() - HEAD else f.length()

    /** Encrypts, in place, a file that was saved before encryption existed. */
    fun encryptInPlace(c: Context, f: File): Boolean {
        if (isEncrypted(f)) return true
        val tmp = File(f.parentFile, f.name + ".enc_tmp")
        return try {
            f.inputStream().use { encrypt(c, it, tmp) }
            if (!f.delete() || !tmp.renameTo(f)) { tmp.delete(); false } else true
        } catch (e: Exception) { tmp.delete(); false }
    }

    /** Lets Android's media readers (thumbnails, length) read an encrypted file at any point. */
    class Source(private val c: Context, private val f: File) : MediaDataSource() {
        private val raf = RandomAccessFile(f, "r")
        private val enc = isEncrypted(f)
        private val iv = ByteArray(16).also { if (enc) { raf.seek(5); raf.readFully(it) } }
        private val size = if (enc) raf.length() - HEAD else raf.length()

        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size0: Int): Int {
            if (position >= size) return -1
            val n = minOf(size0.toLong(), size - position).toInt()
            raf.seek(position + if (enc) HEAD else 0)
            raf.readFully(buffer, offset, n)
            if (enc) {
                val ci = ctr(c, iv, Cipher.DECRYPT_MODE, position)
                val plain = ci.update(buffer, offset, n)
                System.arraycopy(plain, 0, buffer, offset, n)
            }
            return n
        }

        override fun getSize(): Long = size
        override fun close() { raf.close() }
    }
}
