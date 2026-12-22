package com.shamar.videosaver

import android.app.Activity
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.Settings
import java.io.File

/**
 * Installs a downloaded APK over this app (same signing key) by opening Android's own installer screen.
 * This works on every phone (also Xiaomi/MIUI, which blocks the silent PackageInstaller flow).
 */
object ApkInstaller {
    const val AUTHORITY = "com.shamar.videosaver.apk"

    /** Android 8+: the user must allow this app to install apps once. */
    fun canInstall(a: Activity): Boolean = Build.VERSION.SDK_INT < 26 || a.packageManager.canRequestPackageInstalls()

    fun openInstallSettings(a: Activity) {
        if (Build.VERSION.SDK_INT >= 26) {
            a.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + a.packageName)))
        }
    }

    fun install(a: Activity, path: String) {
        val src = File(path)
        require(src.isFile && src.length() > 0) { "The downloaded file is missing" }
        val dir = File(a.cacheDir, "apk").apply { mkdirs() }
        val apk = File(dir, "update.apk")
        if (src.canonicalPath != apk.canonicalPath) src.copyTo(apk, overwrite = true)
        val uri = Uri.parse("content://$AUTHORITY/update.apk")
        @Suppress("DEPRECATION")
        val i = Intent(Intent.ACTION_INSTALL_PACKAGE)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
            .putExtra(Intent.EXTRA_RETURN_RESULT, false)
        try {
            a.startActivity(i)
        } catch (_: android.content.ActivityNotFoundException) {
            // some phones (Xiaomi) only answer the plain "view" form
            a.startActivity(Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}

/** Gives Android's installer read access to cache/apk/update.apk only. */
class ApkProvider : ContentProvider() {
    override fun onCreate() = true
    private fun file(uri: Uri): File {
        val name = uri.lastPathSegment ?: ""
        require(name == "update.apk") { "No such file" }
        return File(File(context!!.cacheDir, "apk"), name)
    }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor =
        ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    override fun getType(uri: Uri) = "application/vnd.android.package-archive"
    override fun query(uri: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? {
        val f = file(uri)
        val c = android.database.MatrixCursor(arrayOf(android.provider.OpenableColumns.DISPLAY_NAME, android.provider.OpenableColumns.SIZE))
        c.addRow(arrayOf<Any>(f.name, f.length()))
        return c
    }
    override fun insert(uri: Uri, v: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0
}
