package com.shamar.videosaver

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.File
import java.security.KeyStore
import java.security.SecureRandom
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * The chats of the person, kept on this phone and nowhere else, one file for each chat: chats/<account>/<chat>.
 * Every file is encrypted (AES-GCM). Its key is itself encrypted with a key that lives in the phone's Keystore and cannot be
 * taken out of this phone, so a copy of the files is worth nothing.
 */
object ChatStore {
    private const val ALIAS = "zonara_chats"
    private const val MAX = 400      // chats of one account
    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var key: SecretKey? = null

    private fun root(c: Context) = File(c.filesDir, "chats")
    private val SAFE = Regex("[a-f0-9]{8,64}")
    private fun dir(c: Context, acc: String) = File(root(c), acc)

    private fun wrapping(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
        return g.generateKey()
    }

    /** The key of the files. When the phone lost the one that opens it (a factory quirk), the old files are of no use and go. */
    private fun fileKey(c: Context): SecretKey {
        key?.let { return it }
        val p = c.getSharedPreferences("chat_store", Context.MODE_PRIVATE)
        val had = p.getString("k", null)
        if (had != null) try {
            val b = Base64.decode(had, Base64.NO_WRAP)
            val x = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, wrapping(), GCMParameterSpec(128, b, 0, 12)) }
            return SecretKeySpec(x.doFinal(b, 12, b.size - 12), "AES").also { key = it }
        } catch (e: Exception) { root(c).deleteRecursively() }
        val raw = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val x = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, wrapping()) }
        p.edit().putString("k", Base64.encodeToString(x.iv + x.doFinal(raw), Base64.NO_WRAP)).commit()
        return SecretKeySpec(raw, "AES").also { key = it }
    }

    private fun read(c: Context, acc: String, chat: String): String? {
        val f = File(dir(c, acc), chat)
        if (!f.isFile) return null
        return try {
            val b = f.readBytes()
            val x = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, fileKey(c), GCMParameterSpec(128, b, 0, 12))
                updateAAD("$acc/$chat".toByteArray())
            }
            String(x.doFinal(b, 12, b.size - 12))
        } catch (e: Exception) { f.delete(); null }
    }

    private fun write(c: Context, acc: String, chat: String, text: String) {
        val d = dir(c, acc).apply { mkdirs() }
        val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
        val x = Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.ENCRYPT_MODE, fileKey(c), GCMParameterSpec(128, iv))
            updateAAD("$acc/$chat".toByteArray())
        }
        val tmp = File(d, "$chat.tmp")
        tmp.writeBytes(iv + x.doFinal(text.toByteArray()))
        if (!tmp.renameTo(File(d, chat))) tmp.delete()
        val all = d.listFiles().orEmpty()
        if (all.size > MAX) all.sortedBy { it.lastModified() }.take(all.size - MAX).forEach { it.delete() }
    }

    /** what: get | put | drop (one chat, one account when [chat] is empty, everything when [acc] is empty too). */
    fun ask(c: Context, what: String, acc: String, chat: String, text: String, answer: (Any?) -> Unit) {
        val app = c.applicationContext
        if (Build.VERSION.SDK_INT < 23) return answer(null)
        if ((acc.isNotEmpty() && !SAFE.matches(acc)) || (chat.isNotEmpty() && !SAFE.matches(chat))) return answer(null)
        work.execute {
            var out: Any? = null
            try {
                when (what) {
                    "get" -> out = read(app, acc, chat)
                    "put" -> if (acc.isNotEmpty() && chat.isNotEmpty()) write(app, acc, chat, text)
                    "drop" -> if (acc.isEmpty()) root(app).deleteRecursively() else if (chat.isEmpty()) dir(app, acc).deleteRecursively() else File(dir(app, acc), chat).delete()
                }
            } catch (e: Exception) { android.util.Log.w("ZonaraChats", "$what: ${e.javaClass.simpleName}") }
            main.post { answer(out) }
        }
    }
}
