package com.shamar.videosaver

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.ComponentName
import android.app.job.JobScheduler
import android.app.job.JobInfo
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import kotlin.concurrent.thread

/**
 * In-app updater (v3).
 *  - Asks the license server (GET /api/update) for the newest version.
 *  - "Update now" downloads the APK INSIDE the app (own downloader, no browser, no system download manager).
 *    Progress, speed (MB/s), time left and size are shown in the card, in Settings and in a notification
 *    that carries the Vidro icon. A small foreground service keeps the download alive when the app is closed.
 *  - When the download is complete the Android installer opens (or tap the "ready" notification).
 *  - force=true (or this app older than "min"): the card cannot be closed until the update is installed.
 */
object AppUpdater {
    class Info(val code: Int, val name: String, val url: String, val notes: String, val force: Boolean, val min: Int)
    enum class State { IDLE, DOWNLOADING, READY }

    private const val CHANNEL_DL = "vidro_update_dl"
    private const val CHANNEL_DONE = "vidro_update"
    const val ACTION_CANCEL = "com.shamar.videosaver.UPDATE_CANCEL"
    const val NOTIF_ID = 77
    private const val READY_ID = 78
    private const val NEW_ID = 79
    private const val JOB_ID = 7801
    private const val CHANNEL_NEW = "vidro_update_new"
    private val main = Handler(Looper.getMainLooper())
    private val listeners = ArrayList<() -> Unit>()
    @Volatile private var pushSubscribeInProgress = false

    @Volatile var state = State.IDLE
        private set
    @Volatile var percent = 0
        private set
    @Volatile var speed = 0L          // bytes per second (smoothed)
        private set
    @Volatile var gotBytes = 0L
        private set
    @Volatile var totalBytes = 0L     // -1 / 0 when the server does not tell the size
        private set
    @Volatile var info: Info? = null
        private set

    private var lastCheck = 0L
    private var shownFor = 0
    private var autoTried = false
    private var apk: File? = null
    @Volatile private var gen = 0     // bumped when a download is thrown away, so the old worker stops
    private var iconBmp: Bitmap? = null

    private class V(val bar: ProgressBar, val status: TextView, val primary: TextView, val later: TextView?)
    private var dlg: AlertDialog? = null
    private var view: V? = null

    // ------------------------------------------------------------------ text helpers

    private fun fmtSpeed(b: Long) =
        if (b >= 1_048_576) String.format(Locale.US, "%.1f MB/s", b / 1_048_576.0) else "${b / 1024} KB/s"

    private fun fmtSize(b: Long) = String.format(Locale.US, "%.1f MB", b / 1_048_576.0)

    private fun fmtEta(sec: Long) = if (sec >= 60) "${sec / 60}m ${sec % 60}s" else "${sec}s"

    /** "45%  \u2022  2.3 MB/s  \u2022  12s left" */
    private fun detail(): String {
        val sb = StringBuilder()
        sb.append(if (totalBytes > 0) "$percent%" else fmtSize(gotBytes))
        sb.append("  \u2022  ").append(if (speed > 0) fmtSpeed(speed) else "starting...")
        if (speed > 0 && totalBytes > 0) sb.append("  \u2022  ").append(fmtEta(((totalBytes - gotBytes) / speed).coerceAtLeast(0))).append(" left")
        return sb.toString()
    }

    // ------------------------------------------------------------------ public API

    @Suppress("DEPRECATION")
    fun currentCode(c: Context): Int {
        val p = c.packageManager.getPackageInfo(c.packageName, 0)
        return if (Build.VERSION.SDK_INT >= 28) p.longVersionCode.toInt() else p.versionCode
    }

    private fun versionName(c: Context): String =
        try { c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: "" } catch (e: Exception) { "" }

    /** When this app was last installed / replaced (changes every time an update is installed over it). */
    private fun installedAt(c: Context): Long =
        try { c.packageManager.getPackageInfo(c.packageName, 0).lastUpdateTime } catch (e: Exception) { 0L }

    /** Releases that were already installed. Kept apart from prefs() because clear() wipes that one. */
    private fun ackPrefs(c: Context) = c.getSharedPreferences("updater_ack", Context.MODE_PRIVATE)

    private fun acked(c: Context, i: Info): Boolean {
        val p = ackPrefs(c)
        return p.getInt("code", -1) == i.code && p.getString("name", null) == i.name
    }

    /**
     * Newer than what is installed. The version NAME is checked too, and so is the release that was installed last,
     * so an app that was just updated never offers the same update again (even if the APK's own version number
     * differs from the release tag).
     */
    private fun newer(c: Context, i: Info) =
        i.code > currentCode(c) && !(i.name.isNotEmpty() && i.name == versionName(c)) && !acked(c, i)

    /** Settings screen: get told when the state or the percent changes (runs on the main thread). */
    fun listen(l: () -> Unit) { if (!listeners.contains(l)) listeners.add(l) }
    fun unlisten(l: () -> Unit) { listeners.remove(l) }

    /** One line for the update row in Settings. */
    fun statusLine(c: Context): String {
        restore(c.applicationContext)
        val i = info
        val n = if (i == null) "" else i.name.ifEmpty { i.code.toString() }
        return when {
            state == State.DOWNLOADING -> "Downloading $n  \u2022  " + detail()
            state == State.READY -> "Update $n is ready  \u2022  tap to install"
            i != null && newer(c, i) -> "Update $n available  \u2022  tap to update"
            else -> "Version " + (try { c.packageManager.getPackageInfo(c.packageName, 0).versionName } catch (e: Exception) { "" })
        }
    }

    /** Tap on the update row in Settings. */
    fun onRowClick(a: Activity) {
        restore(a.applicationContext)
        when {
            state == State.READY -> install(a)
            state == State.DOWNLOADING -> showDialog(a)
            info != null && newer(a, info!!) -> showDialog(a)
            else -> checkNow(a)
        }
    }

    /** Call from onResume of every screen that should enforce updates. Safe to call often. */
    /** Starts the background check (about every 3 hours, only with internet, survives a restart of the phone). */
    fun scheduleChecks(c: Context) {
        try {
            val js = c.getSystemService(JobScheduler::class.java)
            if (js.getPendingJob(JOB_ID) != null) return
            js.schedule(
                JobInfo.Builder(JOB_ID, ComponentName(c, UpdateCheckJob::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(3L * 60 * 60 * 1000)
                    .setPersisted(true)
                    .build()
            )
        } catch (e: Exception) { }
    }

    /** Runs in the background (app closed): when a newer version exists, show one notification for it. */
    fun backgroundCheck(c: Context) {
        restore(c)
        if (state != State.IDLE) return                       // already downloading / ready to install
        val i = fetch() ?: return
        if (i.url.isEmpty() || !newer(c, i)) return
        // this must be remembered even if the person never opens the app again (only the floating button):
        // otherwise a forced update found only here would never be enforced
        rememberForced(c, i)
        if (mustUpdate(c, i)) disableBubble(c)
        announce(c, i.code, i.name, i.notes, i.force)
    }

    /** A forced update is outstanding: the floating button cannot keep working around it, so it turns itself off. */
    private fun disableBubble(c: Context) {
        if (!BubbleService.isOn(c)) return
        c.getSharedPreferences("vidro", Context.MODE_PRIVATE).edit().putBoolean("bubble_on", false).apply()
        try { c.getSystemService(JobScheduler::class.java)?.cancel(7803) } catch (e: Exception) { }
        try { BubbleService.inst?.stopSelf() } catch (e: Exception) { }
    }

    /** Shows the "new update" notification (once per version). Used by the background check and by the push message. */
    fun announce(c: Context, code: Int, name: String, notes: String, force: Boolean) {
        if (code <= currentCode(c)) return                     // not newer than the installed version
        restore(c)
        if (state != State.IDLE) return
        val p = prefs(c)
        if (p.getInt("notified_code", 0) == code) return       // this version was already announced
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            if (!nm.areNotificationsEnabled()) {
                android.util.Log.w("VidroPush", "Notification permission/channel is disabled; cannot show release alert")
                return
            }
            nm.createNotificationChannel(NotificationChannel(CHANNEL_NEW, "New versions", NotificationManager.IMPORTANCE_HIGH))
            val open = Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val pi = PendingIntent.getActivity(c, NEW_ID, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val line = notes.lineSequence().firstOrNull { it.isNotBlank() }?.trim().orEmpty()
            val ver = if (name.isNotEmpty()) " (v$name)" else ""
            val b = Notification.Builder(c, CHANNEL_NEW)
                .setSmallIcon(R.drawable.ic_stat_vidro)
                .setColor(0xFF0F9D6E.toInt())
                .setContentTitle(if (force) "Vidro update required$ver" else "New Vidro update$ver")
                .setContentText(if (line.isNotEmpty()) line else "Tap to update")
                .setContentIntent(pi)
                .setAutoCancel(true)
            appIcon(c)?.let { b.setLargeIcon(it) }
            nm.notify(NEW_ID, b.build())
            p.edit().putInt("notified_code", code).apply()
        } catch (e: Exception) { }
    }

    /** Subscribe this installation to release announcements. Failed attempts are retried on the next app open. */
    fun subscribePush(c: Context) {
        val p = prefs(c)
        if (p.getBoolean("push_sub", false)) return
        synchronized(this) {
            if (pushSubscribeInProgress || p.getBoolean("push_sub", false)) return
            pushSubscribeInProgress = true
        }
        try {
            com.google.firebase.messaging.FirebaseMessaging.getInstance().subscribeToTopic("updates")
                .addOnCompleteListener { task ->
                    if (task.isSuccessful) {
                        p.edit().putBoolean("push_sub", true).apply()
                        android.util.Log.i("VidroPush", "Subscribed to updates topic")
                    } else {
                        android.util.Log.w("VidroPush", "Could not subscribe to updates topic", task.exception)
                    }
                    synchronized(this) { pushSubscribeInProgress = false }
                }
        } catch (e: Throwable) {
            synchronized(this) { pushSubscribeInProgress = false }
            android.util.Log.w("VidroPush", "Firebase push subscription unavailable", e)
        }
    }

    /** FCM may rotate its token; clear the local flag and subscribe the new token again. */
    fun resubscribePush(c: Context) {
        prefs(c).edit().putBoolean("push_sub", false).apply()
        subscribePush(c)
    }

    fun check(a: Activity) {
        val app = a.applicationContext
        restore(app)
        scheduleChecks(app)
        subscribePush(app)
        try { a.getSystemService(NotificationManager::class.java).cancel(NEW_ID) } catch (e: Exception) { }
        val cur = currentCode(app)
        // a required update seen before (even with the internet off now)
        if (info == null) savedForced(app)?.let { info = it }
        if (mustUpdateNow(app)) disableBubble(app)
        info?.let { i ->
            if (newer(app, i)) { maybeShow(a, i) } else { info = null }
        }
        if (state == State.IDLE) cancelNotifs(app)
        if (state == State.READY && !autoTried) {
            val i = info
            if (i != null && newer(app, i)) { autoTried = true; install(a) }
        }
        val now = System.currentTimeMillis()
        if (now - lastCheck < 60_000) return
        lastCheck = now
        thread {
            val i = fetch() ?: return@thread            // offline / server down: do not block the person
            main.post {
                if (i.url.isEmpty() || !newer(app, i)) { info = null; changed(); return@post }
                rememberForced(app, i)
                if (mustUpdate(app, i)) disableBubble(app)
                if (state != State.IDLE && prefs(app).getInt("code", 0) != i.code) discard(app)
                info = i
                changed()
                if (!a.isFinishing && !a.isDestroyed) maybeShow(a, i)
            }
        }
    }

    /** For the "Check for updates" button: checks right now and always tells the person the result. */
    fun checkNow(a: Activity) {
        val app = a.applicationContext
        restore(app)
        val cur = currentCode(app)
        if (state != State.IDLE && info != null) { showDialog(a); return }
        Toast.makeText(a, "Checking for updates...", Toast.LENGTH_SHORT).show()
        thread {
            val i = fetch()
            main.post {
                if (a.isFinishing || a.isDestroyed) return@post
                when {
                    i == null -> Toast.makeText(a, if (Err.online(a)) Err.SERVER else Err.NO_NET, Toast.LENGTH_LONG).show()
                    i.url.isEmpty() || !newer(app, i) -> Toast.makeText(a, "You are on the latest version", Toast.LENGTH_LONG).show()
                    else -> { info = i; changed(); shownFor = i.code; showDialog(a) }
                }
            }
        }
    }

    // ------------------------------------------------------------------ server

    private fun fetch(): Info? = try {
        val c = URL(License.SERVER + "/api/update").openConnection() as HttpURLConnection
        c.connectTimeout = 8000
        c.readTimeout = 8000
        val j = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
        Info(j.optInt("code"), j.optString("name"), j.optString("url"), j.optString("notes"),
            j.optBoolean("force"), j.optInt("min"))
    } catch (e: Exception) { null }

    private fun mustUpdate(c: Context, i: Info) = i.force || currentCode(c) < i.min

    // A required update is remembered on the phone, so turning the internet off (or using only the floating button)
    // does not get around it. Kept apart from the download state, which is cleared on errors.
    private fun fp(c: Context) = c.getSharedPreferences("upd_force", Context.MODE_PRIVATE)

    private fun rememberForced(c: Context, i: Info) {
        if (!mustUpdate(c, i)) return
        fp(c).edit().putInt("code", i.code).putString("name", i.name).putString("url", i.url).putString("notes", i.notes).apply()
    }

    private fun savedForced(c: Context): Info? {
        val p = fp(c)
        val code = p.getInt("code", 0)
        if (code <= currentCode(c)) { if (code != 0) p.edit().clear().apply(); return null }
        val url = p.getString("url", "") ?: ""
        if (url.isEmpty()) return null
        return Info(code, p.getString("name", "") ?: "", url, p.getString("notes", "") ?: "", true, 0)
    }

    /** true while a required update is not installed yet: downloads stop until it is. */
    fun mustUpdateNow(c: Context): Boolean = savedForced(c) != null

    // ------------------------------------------------------------------ saved state (survives the app being closed)

    private fun prefs(c: Context) = c.getSharedPreferences("updater", Context.MODE_PRIVATE)

    private fun save(c: Context, i: Info, f: File, done: Boolean) {
        prefs(c).edit().putBoolean("done", done).putInt("code", i.code).putString("name", i.name).putString("url", i.url)
            .putString("notes", i.notes).putBoolean("force", i.force).putInt("min", i.min).putString("path", f.absolutePath)
            .putLong("base", installedAt(c)).apply()      // app install time when the download began: a change later = update installed
    }

    private fun clear(c: Context) {
        val path = prefs(c).getString("path", "") ?: ""
        if (path.isNotEmpty()) try { File(path).delete() } catch (e: Exception) { }
        prefs(c).edit().clear().apply()
        cancelNotifs(c)
        state = State.IDLE
        percent = 0; speed = 0; gotBytes = 0; totalBytes = 0
        apk = null
    }

    /** Throws away a half or fully downloaded older update. */
    private fun discard(c: Context) {
        gen++
        stopService(c)
        clear(c)
    }

    /** The person pressed Cancel (in the notification or in Settings) during a download. */
    fun cancel(c: Context) {
        discard(c)
        changed()
    }

    /** Picks up a finished download from an earlier run (a half download cannot be continued after the app was killed). */
    private fun restore(c: Context) {
        val p = prefs(c)
        val code = p.getInt("code", 0)
        // The app itself was replaced after this update was downloaded: the update WAS installed.
        // Remember it, so it is never offered again, and throw the old download away.
        if (code != 0 && p.getLong("base", 0L) != installedAt(c)) {
            ackPrefs(c).edit().putInt("code", code).putString("name", p.getString("name", "") ?: "").apply()
            clear(c)
            return
        }
        if (state != State.IDLE) return
        if (code == 0) return
        val savedName = p.getString("name", "") ?: ""
        if (code <= currentCode(c) || (savedName.isNotEmpty() && savedName == versionName(c))) { clear(c); return }      // already installed
        val f = File(p.getString("path", "") ?: "")
        if (p.getBoolean("done", false) && f.exists() && f.length() > 0) {
            info = Info(code, p.getString("name", "") ?: "", p.getString("url", "") ?: "", p.getString("notes", "") ?: "",
                p.getBoolean("force", false), p.getInt("min", 0))
            apk = f; state = State.READY; percent = 100
            changed()
        } else clear(c)
    }

    // ------------------------------------------------------------------ download

    private fun canInstall(a: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 26 && !a.packageManager.canRequestPackageInstalls()) {
            Toast.makeText(a, "Allow \"Install unknown apps\" for Vidro, then come back and tap Update now", Toast.LENGTH_LONG).show()
            a.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + a.packageName))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return false
        }
        return true
    }

    private fun start(a: Activity) {
        val i = info ?: return
        val ctx = a.applicationContext
        if (!canInstall(a)) return
        val dir = ctx.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
        if (dir == null) { Toast.makeText(a, "No storage available for the update", Toast.LENGTH_LONG).show(); return }
        val f = File(dir, "Vidro-" + i.code + ".apk")
        // a part already downloaded for this same version is kept: the download goes on from there
        if (prefs(ctx).getBoolean("done", false)) f.delete()
        if (Build.VERSION.SDK_INT >= 33 && a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            a.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 77)
        gen++
        val my = gen
        apk = f
        state = State.DOWNLOADING
        percent = 0; speed = 0; gotBytes = 0; totalBytes = 0
        save(ctx, i, f, false)
        try { ContextCompat.startForegroundService(ctx, Intent(ctx, UpdateService::class.java)) } catch (e: Exception) { }
        thread { runDownload(ctx, i, f, my) }
        changed()
        if (!mustUpdate(ctx, i)) {
            // the person can keep using the app while it downloads
            dlg?.dismiss()
            Toast.makeText(a, "Downloading the app update... progress is in the notification bar and Settings.", Toast.LENGTH_LONG).show()
        }
    }

    private fun online(ctx: Context): Boolean = try {
        val cm = ctx.getSystemService(android.net.ConnectivityManager::class.java)
        cm.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    } catch (e: Exception) { true }

    /**
     * Downloads the APK. When the connection drops (or data / Wi-Fi is turned off) it waits for the internet and goes on
     * from the bytes already saved (HTTP Range), instead of starting again from 0.
     */
    private fun runDownload(ctx: Context, i: Info, f: File, my: Int) {
        var fails = 0
        var total = -1L
        val buf = ByteArray(64 * 1024)
        var ema = 0.0
        while (true) {
            if (gen != my) return
            if (!online(ctx)) {
                speed = 0
                publish(ctx)
                while (!online(ctx)) { if (gen != my) return; Thread.sleep(1500) }
            }
            var conn: HttpURLConnection? = null
            try {
                val have = if (f.exists()) f.length() else 0L
                if (total > 0 && have >= total) break
                conn = URL(i.url).openConnection() as HttpURLConnection
                conn.connectTimeout = 15_000
                conn.readTimeout = 20_000
                conn.instanceFollowRedirects = true
                conn.setRequestProperty("Accept-Encoding", "identity")      // so the size matches the real file
                if (have > 0) conn.setRequestProperty("Range", "bytes=$have-")
                val http = conn.responseCode
                if (http == 416 && have > 0) break                          // the whole file is already here
                if (http !in 200..299) { if (gen == my) fail(ctx, "Update server answered $http. Try again later."); return }
                val append = http == 206 && have > 0
                total = if (append) {
                    conn.getHeaderField("Content-Range")?.substringAfter('/')?.toLongOrNull() ?: (have + conn.contentLengthLong)
                } else conn.contentLengthLong
                totalBytes = total
                var read = if (append) have else 0L
                var lastT = SystemClock.elapsedRealtime()
                var lastB = read
                conn.inputStream.use { inp ->
                    java.io.FileOutputStream(f, append).use { out ->
                        while (true) {
                            if (gen != my) { f.delete(); return }          // thrown away
                            val n = inp.read(buf)
                            if (n < 0) break
                            out.write(buf, 0, n)
                            read += n
                            val now = SystemClock.elapsedRealtime()
                            if (now - lastT >= 500) {
                                val inst = (read - lastB) * 1000.0 / (now - lastT)
                                ema = if (ema == 0.0) inst else ema * 0.7 + inst * 0.3
                                lastT = now; lastB = read
                                gotBytes = read
                                speed = ema.toLong()
                                percent = if (total > 0) (read * 100 / total).toInt().coerceIn(0, 100) else 0
                                publish(ctx)
                            }
                        }
                    }
                }
                if (total <= 0 || f.length() >= total) break
                // the stream ended early: go on from here
            } catch (e: Exception) {
                if (gen != my) return
                // no internet: wait as long as it takes; a real error while online: a few tries
                if (online(ctx) && ++fails >= 6) { fail(ctx, "Update download failed. Check your internet and try again."); return }
                try { Thread.sleep(2000) } catch (x: Exception) { }
            } finally {
                try { conn?.disconnect() } catch (e: Exception) { }
            }
        }
        if (gen != my) return
        if (total > 0 && f.length() != total) { f.delete(); fail(ctx, "Download was cut off. Check your internet and try again."); return }
        val head = ByteArray(2)
        val ok = f.inputStream().use { it.read(head) == 2 } && head[0] == 'P'.code.toByte() && head[1] == 'K'.code.toByte()
        if (!ok) { f.delete(); fail(ctx, "The update link is not an APK file. Tell the developer."); return }
        gotBytes = f.length()
        finish(ctx)
    }

    private fun publish(ctx: Context) {
        try { ctx.getSystemService(NotificationManager::class.java).notify(NOTIF_ID, progressNotification(ctx)) } catch (e: Exception) { }
        changed()
    }

    private fun finish(ctx: Context) {
        prefs(ctx).edit().putBoolean("done", true).apply()
        state = State.READY
        percent = 100
        speed = 0
        stopService(ctx)
        changed()
        // install by itself: no tap needed (the "tap to install" notification only appears if this fails)
        main.post { if (info != null) install(ctx) }
    }

    private fun fail(ctx: Context, msg: String) {
        stopService(ctx)
        clear(ctx)
        main.post { Toast.makeText(ctx, msg, Toast.LENGTH_LONG).show() }
        changed()
    }

    /** Removes the "downloading" and "ready" notifications (an old one must never come back after the update). */
    private fun cancelNotifs(c: Context) {
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            nm.cancel(NOTIF_ID)
            nm.cancel(READY_ID)
        } catch (e: Exception) { }
    }

    private fun stopService(ctx: Context) {
        try { ctx.stopService(Intent(ctx, UpdateService::class.java)) } catch (e: Exception) { }
    }

    // ------------------------------------------------------------------ notifications (with the Vidro icon)

    private fun appIcon(c: Context): Bitmap? {
        iconBmp?.let { return it }
        return try {
            val d = ContextCompat.getDrawable(c, R.mipmap.ic_launcher) ?: return null
            val bmp = Bitmap.createBitmap(160, 160, Bitmap.Config.ARGB_8888)
            d.setBounds(0, 0, 160, 160)
            d.draw(Canvas(bmp))
            iconBmp = bmp
            bmp
        } catch (e: Exception) { null }
    }

    private fun openApp(c: Context): PendingIntent? {
        val li = c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return null
        return PendingIntent.getActivity(c, 0, li, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    /** The ongoing "Downloading Vidro x.y.z" notification. Also used by UpdateService as its foreground notification. */
    fun progressNotification(c: Context): Notification {
        val nm = c.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL_DL, "Update download", NotificationManager.IMPORTANCE_LOW))
        val n = info?.name?.ifEmpty { null } ?: ""
        val b = Notification.Builder(c, CHANNEL_DL)
            .setSmallIcon(R.drawable.ic_stat_vidro)
            .setColor(0xFF0F9D6E.toInt())
            .setContentTitle("Downloading app update $n".trim())
            .setContentText(detail())
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setProgress(100, percent, totalBytes <= 0)
        appIcon(c)?.let { b.setLargeIcon(it) }
        openApp(c)?.let { b.setContentIntent(it) }
        // Cancel button in the notification
        val cancelIntent = Intent(c, UpdateActionReceiver::class.java).setAction(ACTION_CANCEL)
        val cpi = PendingIntent.getBroadcast(c, 91, cancelIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        b.addAction(Notification.Action.Builder(null, "Cancel", cpi).build())
        if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return b.build()
    }

    private fun notifyReady(c: Context) {
        val f = apk ?: return
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL_DONE, "App updates", NotificationManager.IMPORTANCE_HIGH))
            val pi = PendingIntent.getActivity(c, READY_ID, installIntent(c, f), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val b = Notification.Builder(c, CHANNEL_DONE)
                .setSmallIcon(R.drawable.ic_stat_vidro)
            .setColor(0xFF0F9D6E.toInt())
                .setContentTitle("Vidro " + (info?.name ?: "") + " is ready")
                .setContentText("Tap to install the update")
                .setContentIntent(pi)
                .setAutoCancel(true)
            appIcon(c)?.let { b.setLargeIcon(it) }
            nm.notify(READY_ID, b.build())
        } catch (e: Exception) { }
    }

    // ------------------------------------------------------------------ install

    private fun installIntent(c: Context, f: File): Intent {
        val uri = FileProvider.getUriForFile(c, c.packageName + ".fileprovider", f)
        return Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    /** Tells the person the install screen could not open on its own (used by the install result receiver too). */
    fun notifyConfirm(c: Context, confirm: Intent) {
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL_DONE, "App updates", NotificationManager.IMPORTANCE_HIGH))
            val pi = PendingIntent.getActivity(c, READY_ID, confirm, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val b = Notification.Builder(c, CHANNEL_DONE)
                .setSmallIcon(R.drawable.ic_stat_vidro)
                .setColor(0xFF0F9D6E.toInt())
                .setContentTitle("Vidro update is ready")
                .setContentText("Tap to install the update")
                .setContentIntent(pi)
                .setAutoCancel(true)
            appIcon(c)?.let { b.setLargeIcon(it) }
            nm.notify(READY_ID, b.build())
        } catch (e: Exception) { }
    }

    /** True while one of the app's screens is on top (the installer screen may open straight away then). */
    fun inForeground(c: Context): Boolean = try {
        val st = android.app.ActivityManager.RunningAppProcessInfo()
        android.app.ActivityManager.getMyMemoryState(st)
        st.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    } catch (e: Exception) { false }

    /**
     * Installs the downloaded update through Android's PackageInstaller.
     * Android 12+ : when Vidro itself installed the current version, the update goes in with no screen at all.
     * Otherwise (first time, older Android) the system asks for one tap on "Install"; the result comes back to
     * [UpdateInstallReceiver]. If anything fails here, the normal installer screen is opened instead.
     */
    private fun install(c: Context) {
        val f = apk
        if (f == null || !f.exists()) {
            clear(c)
            Toast.makeText(c, "The update file is gone. Please download it again.", Toast.LENGTH_LONG).show()
            changed()
            return
        }
        if (!canInstall(c)) return
        cancelNotifs(c)
        val app = c.applicationContext
        thread {
            try {
                val pi = app.packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setAppPackageName(app.packageName)
                if (Build.VERSION.SDK_INT >= 31)
                    params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
                val id = pi.createSession(params)
                val session = pi.openSession(id)
                try {
                    session.openWrite("vidro.apk", 0, f.length()).use { out ->
                        f.inputStream().use { it.copyTo(out, 256 * 1024) }
                        session.fsync(out)
                    }
                    val i = Intent(app, UpdateInstallReceiver::class.java).setAction("com.shamar.videosaver.INSTALL_RESULT")
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                    session.commit(PendingIntent.getBroadcast(app, id, i, flags).intentSender)
                } catch (e: Exception) {
                    try { session.abandon() } catch (e2: Exception) { }
                    throw e
                } finally {
                    try { session.close() } catch (e: Exception) { }
                }
            } catch (e: Exception) {
                main.post {
                    try {
                        app.startActivity(installIntent(app, f))
                    } catch (e2: Exception) {
                        Toast.makeText(app, "Could not open the installer", Toast.LENGTH_LONG).show()
                        notifyReady(app)
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ the card

    private fun changed() {
        main.post {
            listeners.toList().forEach { try { it() } catch (e: Exception) { } }
            render()
        }
    }

    private fun maybeShow(a: Activity, i: Info) {
        if (dlg?.isShowing == true) return
        if (mustUpdate(a, i) || shownFor != i.code) { shownFor = i.code; showDialog(a) }
    }

    private fun render() {
        val v = view ?: return
        val d = dlg
        if (d == null || !d.isShowing) return
        when (state) {
            State.IDLE -> {
                v.bar.visibility = View.GONE; v.status.visibility = View.GONE
                v.primary.text = "Update now"; v.primary.alpha = 1f; v.primary.isEnabled = true
                v.later?.text = "Later"
            }
            State.DOWNLOADING -> {
                v.bar.visibility = View.VISIBLE; v.bar.progress = percent
                v.status.visibility = View.VISIBLE; v.status.text = detail() + (if (totalBytes > 0) "\n" + fmtSize(gotBytes) + " of " + fmtSize(totalBytes) else "")
                v.primary.text = "Cancel"; v.primary.alpha = 1f; v.primary.isEnabled = true
                v.later?.text = "Hide"
            }
            State.READY -> {
                v.bar.visibility = View.VISIBLE; v.bar.progress = 100
                v.status.visibility = View.VISIBLE; v.status.text = "Download complete. Tap Install to finish."
                v.primary.text = "Install now"; v.primary.alpha = 1f; v.primary.isEnabled = true
                v.later?.text = "Later"
            }
        }
    }

    private fun showDialog(a: Activity) {
        val i = info ?: return
        if (a.isFinishing || a.isDestroyed) return
        dlg?.dismiss()
        val must = mustUpdate(a, i)

        val cCard = Color.parseColor("#FFFFFF")
        val cLine = Color.parseColor("#E4E0D6")
        val cText = Color.parseColor("#16231E")
        val cMuted = Color.parseColor("#6B756F")
        val cAccent = Color.parseColor("#0F9D6E")
        val cBg = Color.parseColor("#F4F1EA")
        fun dp(v: Int) = (v * a.resources.displayMetrics.density).toInt()
        fun box(fill: Int, r: Int, stroke: Int = 0) = GradientDrawable().apply {
            setColor(fill)
            cornerRadius = r * a.resources.displayMetrics.density
            if (stroke != 0) setStroke(dp(1), stroke)
        }
        fun tv(t: String, sp: Float, col: Int, bold: Boolean = false) = TextView(a).apply {
            text = t; textSize = sp; setTextColor(col)
            if (bold) typeface = Typeface.DEFAULT_BOLD
        }
        fun lp(w: Int, h: Int, top: Int = 0) = LinearLayout.LayoutParams(w, h).apply { topMargin = dp(top) }
        val wrap = ViewGroup.LayoutParams.WRAP_CONTENT
        val full = ViewGroup.LayoutParams.MATCH_PARENT

        val card = LinearLayout(a).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(22), dp(22), dp(22), dp(14))
            background = box(cCard, 22, cLine)
        }
        val head = LinearLayout(a).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        val badge = tv("\u2191", 22f, Color.WHITE, true).apply { gravity = Gravity.CENTER; background = box(cAccent, 14) }
        head.addView(badge, LinearLayout.LayoutParams(dp(46), dp(46)))
        val titles = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(14), 0, 0, 0) }
        titles.addView(tv(if (must) "Update required" else "Update available", 19f, cText, true))
        titles.addView(tv("Version " + i.name.ifEmpty { i.code.toString() }, 13f, cMuted))
        head.addView(titles, LinearLayout.LayoutParams(0, wrap, 1f))
        card.addView(head, lp(full, wrap))

        if (i.notes.isNotEmpty()) {
            val n = tv(i.notes, 14f, cText).apply {
                maxLines = 7; ellipsize = TextUtils.TruncateAt.END
                setPadding(dp(14), dp(12), dp(14), dp(12))
                background = box(cBg, 12)
            }
            card.addView(n, lp(full, wrap, 16))
        }
        if (must) card.addView(tv("This update is required to keep using Vidro.", 13f, Color.parseColor("#A86A12")), lp(full, wrap, 12))

        val bar = ProgressBar(a, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100; visibility = View.GONE
            progressTintList = ColorStateList.valueOf(cAccent)
            progressBackgroundTintList = ColorStateList.valueOf(cLine)
        }
        card.addView(bar, lp(full, dp(6), 16))
        val status = tv("", 13f, cMuted).apply { visibility = View.GONE }
        card.addView(status, lp(full, wrap, 8))

        val row = LinearLayout(a).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.END or Gravity.CENTER_VERTICAL }
        val later = if (must) null else tv("Later", 15f, cMuted, true).apply { setPadding(dp(16), dp(12), dp(16), dp(12)) }
        val primary = tv("Update now", 15f, Color.WHITE, true).apply {
            gravity = Gravity.CENTER
            setPadding(dp(26), dp(12), dp(26), dp(12))
            background = box(cAccent, 14)
        }
        if (later != null) row.addView(later, LinearLayout.LayoutParams(wrap, wrap))
        row.addView(primary, LinearLayout.LayoutParams(wrap, wrap).apply { leftMargin = dp(6) })
        card.addView(row, lp(full, wrap, 18))

        val d = AlertDialog.Builder(a).setView(card).setCancelable(!must).create()
        d.setCanceledOnTouchOutside(!must)
        d.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        d.setOnDismissListener { if (dlg === d) { dlg = null; view = null } }
        later?.setOnClickListener { d.dismiss() }
        primary.setOnClickListener {
            when (state) {
                State.IDLE -> start(a)
                State.READY -> install(a)
                State.DOWNLOADING -> { cancel(a.applicationContext); Toast.makeText(a, "Update download cancelled", Toast.LENGTH_SHORT).show() }
            }
        }
        view = V(bar, status, primary, later)
        dlg = d
        d.show()
        d.window?.setLayout((a.resources.displayMetrics.widthPixels * 0.9f).toInt(), WindowManager.LayoutParams.WRAP_CONTENT)
        render()
    }
}
