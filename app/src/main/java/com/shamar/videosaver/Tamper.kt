package com.shamar.videosaver

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.security.MessageDigest

/**
 * Checks that this really is the original Vidro, signed with the developer's key. If someone decompiles the app,
 * changes it and signs it again, the signature no longer matches, and the app refuses to run. This does not touch
 * the phone in any way; it only stops a modified copy of Vidro from working.
 */
object Tamper {
    // SHA-256 of the real signing certificate
    private const val GOOD = "A37974F4EC0AF23FBC5C662B3101E5F58D8C2D1D19600DEE5EC64E0729E10179"

    private fun certs(c: Context): List<ByteArray> {
        return try {
            val pm = c.packageManager
            if (Build.VERSION.SDK_INT >= 28) {
                val info = pm.getPackageInfo(c.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                val s = info.signingInfo ?: return emptyList()
                (if (s.hasMultipleSigners()) s.apkContentsSigners else s.signingCertificateHistory).map { it.toByteArray() }
            } else {
                @Suppress("DEPRECATION", "PackageManagerGetSignatures")
                pm.getPackageInfo(c.packageName, PackageManager.GET_SIGNATURES).signatures.map { it.toByteArray() }
            }
        } catch (e: Exception) { emptyList() }
    }

    private fun sha256(b: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02X".format(it) }

    /** SHA-256 of this app's signing certificate (hex), for the server to check too. "" when it cannot be read. */
    fun sigHash(c: Context): String = certs(c).firstOrNull()?.let { sha256(it) } ?: ""

    /** true when the app is the genuine, unmodified Vidro. */
    fun ok(c: Context): Boolean {
        val list = certs(c)
        if (list.isEmpty()) return true   // could not read (never block a real user over a read error)
        return list.any { sha256(it) == GOOD }
    }
}
