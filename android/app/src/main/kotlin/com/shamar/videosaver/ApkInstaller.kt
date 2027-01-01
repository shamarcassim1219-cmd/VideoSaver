package com.shamar.videosaver

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.Settings
import java.io.File

/**
 * Installs a downloaded APK over this app (same signing key).
 * Android 12 and newer: without another question, in an install session. Older phones, and phones that refuse it
 * (Xiaomi/MIUI blocks it): Android's own installer screen, which works everywhere.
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

    private const val PREFS = "update_self"
    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** true = the install runs by itself and the app closes in a moment. false = the installer screen has to be opened. */
    fun silent(c: Context, path: String, code: Int): Boolean {
        if (Build.VERSION.SDK_INT < 31) return false
        val p = prefs(c)
        if (p.getInt("refused", 0) == code) return false   // tried with this version already
        val src = File(path)
        if (!src.isFile || src.length() <= 0) return false
        val pi = c.packageManager.packageInstaller
        var id = -1
        return try {
            // what an earlier try left behind
            for (s in pi.mySessions) try { pi.abandonSession(s.sessionId) } catch (_: Exception) { }
            val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            params.setAppPackageName(c.packageName)
            params.setSize(src.length())
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            id = pi.createSession(params)
            pi.openSession(id).use { s ->
                s.openWrite("update.apk", 0, src.length()).use { out ->
                    src.inputStream().use { it.copyTo(out, 1 shl 16) }
                    s.fsync(out)
                }
                p.edit().putInt("trying", code).putString("path", path).putLong("at", System.currentTimeMillis()).commit()
                // mutable: Android writes the answer into it. It names our own receiver, so nobody else gets it.
                val back = PendingIntent.getBroadcast(c, id, Intent(c, InstallReceiver::class.java).setAction(InstallReceiver.DONE), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
                s.commit(back.intentSender)
            }
            true
        } catch (e: Exception) {
            android.util.Log.w("ZonaraUpdate", "silent install: ${e.message}")
            if (id >= 0) try { pi.abandonSession(id) } catch (_: Exception) { }
            p.edit().remove("trying").apply()
            false
        }
    }

    /** What the sheet asks while it waits: "run" = still installing, "ask" = the phone wants a yes, or it was refused. */
    fun state(c: Context): String = if (prefs(c).getInt("trying", 0) > 0) "run" else "ask"

    internal fun answered(c: Context, i: Intent) {
        val p = prefs(c)
        val code = p.getInt("trying", 0)
        when (val s = i.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_SUCCESS -> {}   // this process is gone by then; MY_PACKAGE_REPLACED says it
            else -> {
                android.util.Log.w("ZonaraUpdate", "silent install: status $s ${i.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
                p.edit().remove("trying").putInt("refused", code).apply()
                val id = i.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
                if (id >= 0) try { c.packageManager.packageInstaller.abandonSession(id) } catch (_: Exception) { }
                // the sheet sees it and opens the installer screen
            }
        }
    }

    /** The new version is there: say it, because Android closed the app for it. Only after an install of our own. */
    internal fun replaced(c: Context) {
        val p = prefs(c)
        if (p.getInt("trying", 0) <= 0) return
        p.edit().clear().apply()
        UpdateDownloader.clear(c)
        val open = c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return
        // some phones let it come back by itself, the others show the notification
        try { c.startActivity(Intent(open).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) { }
        PushService.show(c, "Zonara is updated", "Tap to open it.", open, "updates", "App updates", DONE_ID)
    }

    const val DONE_ID = 880013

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

/** The answer of our install session, and the sign that the new version is there. Not open to other apps. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        when (i.action) {
            DONE -> ApkInstaller.answered(c, i)
            Intent.ACTION_MY_PACKAGE_REPLACED -> ApkInstaller.replaced(c)
        }
    }
    companion object { const val DONE = "com.shamar.videosaver.INSTALL_DONE" }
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
