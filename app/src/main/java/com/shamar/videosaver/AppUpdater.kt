package com.shamar.videosaver

import android.app.Activity
import android.app.AlertDialog
import android.app.DownloadManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * In-app updater.
 *  - Asks the license server (GET /api/update) which version is the newest.
 *  - If it is newer than this app, shows an "Update" dialog.
 *  - When the server says force=true, or this app is older than "min", the dialog cannot be closed,
 *    so the person cannot use the app until they update.
 *  - The APK downloads with Android's DownloadManager (progress shows in the notification bar),
 *    then the installer opens (also a "tap to install" notification in case the app is in the background).
 */
object AppUpdater {
    class Info(val code: Int, val name: String, val url: String, val notes: String, val force: Boolean, val min: Int)

    private const val CHANNEL = "vidro_update"
    private val ui = Handler(Looper.getMainLooper())
    private var pending: Info? = null
    private var dialog: AlertDialog? = null
    private var lastCheck = 0L
    private var dlId = -1L
    private var apk: File? = null

    @Suppress("DEPRECATION")
    fun currentCode(c: Context): Int {
        val p = c.packageManager.getPackageInfo(c.packageName, 0)
        return if (Build.VERSION.SDK_INT >= 28) p.longVersionCode.toInt() else p.versionCode
    }

    /** Call from onResume of every screen that should enforce updates. Safe to call often. */
    fun check(a: Activity) {
        val app = a.applicationContext
        val cur = currentCode(app)
        // An update we already know about (e.g. the screen was re-created): show it again straight away.
        pending?.let { p ->
            if (p.code > cur) { show(a, p); return } else pending = null
        }
        val now = System.currentTimeMillis()
        if (now - lastCheck < 60_000) return
        lastCheck = now
        thread {
            val i = fetch() ?: return@thread          // offline / server down: do not block the person
            if (i.url.isEmpty() || i.code <= cur) return@thread
            pending = i
            ui.post { if (!a.isFinishing && !a.isDestroyed) show(a, i) }
        }
    }

    /** For the "Check for updates" button: checks right now and always tells the person the result. */
    fun checkNow(a: Activity) {
        val app = a.applicationContext
        val cur = currentCode(app)
        Toast.makeText(a, "Checking for updates...", Toast.LENGTH_SHORT).show()
        thread {
            val i = fetch()
            ui.post {
                if (a.isFinishing || a.isDestroyed) return@post
                when {
                    i == null -> Toast.makeText(a, "Could not check. Check your internet and try again.", Toast.LENGTH_LONG).show()
                    i.url.isEmpty() || i.code <= cur -> Toast.makeText(a, "You are on the latest version", Toast.LENGTH_LONG).show()
                    else -> { pending = i; dialog?.dismiss(); show(a, i) }
                }
            }
        }
    }

    private fun fetch(): Info? = try {
        val c = URL(License.SERVER + "/api/update").openConnection() as HttpURLConnection
        c.connectTimeout = 8000
        c.readTimeout = 8000
        val j = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
        Info(j.optInt("code"), j.optString("name"), j.optString("url"), j.optString("notes"),
            j.optBoolean("force"), j.optInt("min"))
    } catch (e: Exception) { null }

    private fun mustUpdate(c: Context, i: Info) = i.force || currentCode(c) < i.min

    private fun show(a: Activity, i: Info) {
        if (dialog?.isShowing == true) return
        val must = mustUpdate(a, i)
        val msg = StringBuilder("New version ").append(i.name.ifEmpty { i.code.toString() })
        if (i.notes.isNotEmpty()) msg.append("\n\n").append(i.notes)
        if (must) msg.append("\n\nYou need to update before you can keep using Vidro.")
        val b = AlertDialog.Builder(a)
            .setTitle(if (must) "Update required" else "Update available")
            .setMessage(msg.toString())
            .setCancelable(!must)
            .setPositiveButton("Update now", null)       // real click handler below, so the dialog stays open
        if (!must) b.setNegativeButton("Later", null)
        val d = b.create()
        d.setCanceledOnTouchOutside(!must)
        d.show()
        dialog = d
        d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener { start(a, i, d) }
    }

    private fun start(a: Activity, i: Info, d: AlertDialog) {
        val ctx = a.applicationContext
        val btn = d.getButton(AlertDialog.BUTTON_POSITIVE)
        // Android asks once for "install unknown apps" permission for this app.
        if (Build.VERSION.SDK_INT >= 26 && !ctx.packageManager.canRequestPackageInstalls()) {
            Toast.makeText(a, "Allow \"Install unknown apps\" for Vidro, then come back and tap Update now", Toast.LENGTH_LONG).show()
            a.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + ctx.packageName)))
            return
        }
        val dir = ctx.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: ctx.filesDir
        val f = File(dir, "Vidro-" + i.code + ".apk")
        f.delete()
        apk = f
        try {
            val req = DownloadManager.Request(Uri.parse(i.url))
                .setTitle("Vidro " + i.name)
                .setDescription("Downloading update")
                .setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationUri(Uri.fromFile(f))
            val dm = ctx.getSystemService(DownloadManager::class.java)
            dlId = dm.enqueue(req)
        } catch (e: Exception) {
            Toast.makeText(a, "Could not start the download", Toast.LENGTH_LONG).show()
            return
        }
        btn.isEnabled = false
        btn.text = "Downloading... (see notification)"
        val rec = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) {
                if (intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L) != dlId) return
                try { c.unregisterReceiver(this) } catch (e: Exception) { }
                val q = DownloadManager.Query().setFilterById(dlId)
                val ok = c.getSystemService(DownloadManager::class.java).query(q).use { cur ->
                    cur.moveToFirst() && cur.getInt(cur.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)) == DownloadManager.STATUS_SUCCESSFUL
                }
                ui.post {
                    if (ok && f.exists()) {
                        btn.isEnabled = true
                        btn.text = "Install now"
                        btn.setOnClickListener { install(c, f) }
                        install(c, f)
                    } else {
                        btn.isEnabled = true
                        btn.text = "Try again"
                        btn.setOnClickListener { start(a, i, d) }
                        Toast.makeText(c, "Download failed. Check your internet and try again.", Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
        ContextCompat.registerReceiver(ctx, rec, IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE), ContextCompat.RECEIVER_EXPORTED)
    }

    private fun install(c: Context, f: File) {
        val uri = FileProvider.getUriForFile(c, c.packageName + ".fileprovider", f)
        val it = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        // If the app is in the background Android may block the installer window, so also leave a tap-to-install notification.
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "App updates", NotificationManager.IMPORTANCE_HIGH))
            val pi = PendingIntent.getActivity(c, 77, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            nm.notify(77, Notification.Builder(c, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle("Vidro update is ready")
                .setContentText("Tap to install")
                .setContentIntent(pi)
                .setAutoCancel(true)
                .build())
        } catch (e: Exception) { }
        try { c.startActivity(it) } catch (e: Exception) { }
    }
}
