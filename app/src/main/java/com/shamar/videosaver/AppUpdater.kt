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
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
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
import kotlin.concurrent.thread

/**
 * In-app updater (v2).
 *  - Asks the license server (GET /api/update) for the newest version.
 *  - Shows a nice "Update available" card. "Update now" downloads in the BACKGROUND:
 *    the person can close the card and keep using the app. Progress shows in the notification bar and,
 *    through statusLine() / onRowClick(), in the Settings screen.
 *  - When the download is complete a "Update ready - tap to install" notification appears; tapping it opens the installer.
 *  - force=true (or this app older than "min"): the card cannot be closed, the app is blocked until the update is installed.
 */
object AppUpdater {
    class Info(val code: Int, val name: String, val url: String, val notes: String, val force: Boolean, val min: Int)
    enum class State { IDLE, DOWNLOADING, READY }

    private const val CHANNEL = "vidro_update"
    private const val NOTIF_ID = 77
    private val main = Handler(Looper.getMainLooper())
    private val listeners = ArrayList<() -> Unit>()

    @Volatile var state = State.IDLE
        private set
    @Volatile var percent = 0
        private set
    @Volatile var info: Info? = null
        private set

    private var lastCheck = 0L
    private var shownFor = 0
    private var dlId = -1L
    private var apk: File? = null
    private var polling = false
    private var receiverOn = false

    private class V(val bar: ProgressBar, val status: TextView, val primary: TextView, val later: TextView?)
    private var dlg: AlertDialog? = null
    private var view: V? = null

    // ------------------------------------------------------------------ public API

    @Suppress("DEPRECATION")
    fun currentCode(c: Context): Int {
        val p = c.packageManager.getPackageInfo(c.packageName, 0)
        return if (Build.VERSION.SDK_INT >= 28) p.longVersionCode.toInt() else p.versionCode
    }

    /** Settings screen: get told when the state or the percent changes (runs on the main thread). */
    fun listen(l: () -> Unit) { if (!listeners.contains(l)) listeners.add(l) }
    fun unlisten(l: () -> Unit) { listeners.remove(l) }

    /** One line for the update row in Settings. */
    fun statusLine(c: Context): String {
        restore(c.applicationContext)
        val i = info
        val n = if (i == null) "" else i.name.ifEmpty { i.code.toString() }
        return when {
            state == State.DOWNLOADING -> "Downloading $n  \u2022  $percent%"
            state == State.READY -> "Update $n is ready  \u2022  tap to install"
            i != null && i.code > currentCode(c) -> "Update $n available  \u2022  tap to update"
            else -> "Version " + (try { c.packageManager.getPackageInfo(c.packageName, 0).versionName } catch (e: Exception) { "" })
        }
    }

    /** Tap on the update row in Settings. */
    fun onRowClick(a: Activity) {
        restore(a.applicationContext)
        when {
            state == State.READY -> install(a)
            state == State.DOWNLOADING -> showDialog(a)
            info != null && info!!.code > currentCode(a) -> showDialog(a)
            else -> checkNow(a)
        }
    }

    /** Call from onResume of every screen that should enforce updates. Safe to call often. */
    fun check(a: Activity) {
        val app = a.applicationContext
        restore(app)
        val cur = currentCode(app)
        info?.let { i ->
            if (i.code > cur) { maybeShow(a, i) } else { info = null }
        }
        val now = System.currentTimeMillis()
        if (now - lastCheck < 60_000) return
        lastCheck = now
        thread {
            val i = fetch() ?: return@thread            // offline / server down: do not block the person
            main.post {
                if (i.url.isEmpty() || i.code <= cur) { info = null; changed(); return@post }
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
                    i == null -> Toast.makeText(a, "Could not check. Check your internet and try again.", Toast.LENGTH_LONG).show()
                    i.url.isEmpty() || i.code <= cur -> Toast.makeText(a, "You are on the latest version", Toast.LENGTH_LONG).show()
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

    // ------------------------------------------------------------------ saved state (survives the app being closed)

    private fun prefs(c: Context) = c.getSharedPreferences("updater", Context.MODE_PRIVATE)

    private fun save(c: Context, i: Info, f: File) {
        prefs(c).edit().putLong("dl", dlId).putInt("code", i.code).putString("name", i.name).putString("url", i.url)
            .putString("notes", i.notes).putBoolean("force", i.force).putInt("min", i.min).putString("path", f.absolutePath).apply()
    }

    private fun clear(c: Context) {
        val path = prefs(c).getString("path", "") ?: ""
        if (path.isNotEmpty()) try { File(path).delete() } catch (e: Exception) { }
        prefs(c).edit().clear().apply()
        state = State.IDLE
        percent = 0
        dlId = -1L
        apk = null
    }

    /** Throws away a half or fully downloaded older update. */
    private fun discard(c: Context) {
        try { if (dlId >= 0) c.getSystemService(DownloadManager::class.java).remove(dlId) } catch (e: Exception) { }
        clear(c)
    }

    /** Picks up a download that was started earlier (the app may have been closed since). */
    private fun restore(c: Context) {
        if (state != State.IDLE) return
        val p = prefs(c)
        val id = p.getLong("dl", -1L)
        if (id < 0) return
        val code = p.getInt("code", 0)
        if (code <= currentCode(c)) { clear(c); return }      // already installed
        val f = File(p.getString("path", "") ?: "")
        val i = Info(code, p.getString("name", "") ?: "", p.getString("url", "") ?: "", p.getString("notes", "") ?: "",
            p.getBoolean("force", false), p.getInt("min", 0))
        var st = -1
        try {
            c.getSystemService(DownloadManager::class.java).query(DownloadManager.Query().setFilterById(id)).use { cur ->
                if (cur.moveToFirst()) st = cur.getInt(cur.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            }
        } catch (e: Exception) { }
        when {
            st == DownloadManager.STATUS_SUCCESSFUL && f.exists() -> {
                info = i; dlId = id; apk = f; state = State.READY; percent = 100
            }
            st == DownloadManager.STATUS_RUNNING || st == DownloadManager.STATUS_PENDING || st == DownloadManager.STATUS_PAUSED -> {
                info = i; dlId = id; apk = f; state = State.DOWNLOADING
                ensureReceiver(c); poll(c)
            }
            else -> clear(c)
        }
        changed()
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
        f.delete()
        try {
            val req = DownloadManager.Request(Uri.parse(i.url))
                .setTitle("Vidro " + i.name)
                .setDescription("Downloading update")
                .setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                .setDestinationUri(Uri.fromFile(f))
            dlId = ctx.getSystemService(DownloadManager::class.java).enqueue(req)
        } catch (e: Exception) {
            Toast.makeText(a, "Could not start the download", Toast.LENGTH_LONG).show()
            return
        }
        apk = f
        state = State.DOWNLOADING
        percent = 0
        save(ctx, i, f)
        ensureReceiver(ctx)
        poll(ctx)
        changed()
        if (!mustUpdate(ctx, i)) {
            // the person can keep using the app while it downloads
            dlg?.dismiss()
            Toast.makeText(a, "Downloading in the background. Progress is in the notification bar and Settings.", Toast.LENGTH_LONG).show()
        }
    }

    private fun ensureReceiver(ctx: Context) {
        if (receiverOn) return
        receiverOn = true
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) { thread { checkDownload(c.applicationContext) } }
        }
        ContextCompat.registerReceiver(ctx.applicationContext, r, IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE),
            ContextCompat.RECEIVER_EXPORTED)
    }

    private fun poll(ctx: Context) {
        if (polling) return
        polling = true
        thread {
            try {
                while (!checkDownload(ctx)) Thread.sleep(700)
            } catch (e: Exception) { }
            polling = false
        }
    }

    /** Reads the download status. Returns true when the download is finished (done or failed). */
    @Synchronized
    private fun checkDownload(ctx: Context): Boolean {
        if (state != State.DOWNLOADING || dlId < 0) return true
        var found = false
        var st = -1
        var got = 0L
        var tot = 0L
        try {
            ctx.getSystemService(DownloadManager::class.java).query(DownloadManager.Query().setFilterById(dlId)).use { c ->
                if (c.moveToFirst()) {
                    found = true
                    st = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                    got = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                    tot = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                }
            }
        } catch (e: Exception) { return false }
        if (!found) { fail(ctx, "Update download was cancelled"); return true }
        return when (st) {
            DownloadManager.STATUS_SUCCESSFUL -> { finish(ctx); true }
            DownloadManager.STATUS_FAILED -> { fail(ctx, "Update download failed. Check your internet and try again."); true }
            else -> {
                val p = if (tot > 0) (got * 100 / tot).toInt().coerceIn(0, 100) else 0
                if (p != percent) { percent = p; changed() }
                false
            }
        }
    }

    private fun finish(ctx: Context) {
        state = State.READY
        percent = 100
        notifyReady(ctx)
        changed()
        main.post {
            // a person who is blocked by a forced update gets the installer straight away
            val i = info
            if (i != null && dlg?.isShowing == true && mustUpdate(ctx, i)) install(ctx)
        }
    }

    private fun fail(ctx: Context, msg: String) {
        clear(ctx)
        main.post { Toast.makeText(ctx, msg, Toast.LENGTH_LONG).show() }
        changed()
    }

    // ------------------------------------------------------------------ install

    private fun installIntent(c: Context, f: File): Intent {
        val uri = FileProvider.getUriForFile(c, c.packageName + ".fileprovider", f)
        return Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    private fun notifyReady(c: Context) {
        val f = apk ?: return
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "App updates", NotificationManager.IMPORTANCE_HIGH))
            val pi = PendingIntent.getActivity(c, NOTIF_ID, installIntent(c, f), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            nm.notify(NOTIF_ID, Notification.Builder(c, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle("Vidro " + (info?.name ?: "") + " is ready")
                .setContentText("Tap to install the update")
                .setContentIntent(pi)
                .setAutoCancel(true)
                .build())
        } catch (e: Exception) { }
    }

    /** Opens the Android installer for the downloaded update. */
    private fun install(c: Context) {
        val f = apk
        if (f == null || !f.exists()) {
            clear(c)
            Toast.makeText(c, "The update file is gone. Please download it again.", Toast.LENGTH_LONG).show()
            changed()
            return
        }
        if (!canInstall(c)) return
        try {
            c.startActivity(installIntent(c, f))
        } catch (e: Exception) {
            Toast.makeText(c, "Could not open the installer (FileProvider missing in AndroidManifest?)", Toast.LENGTH_LONG).show()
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
                v.status.visibility = View.VISIBLE; v.status.text = "Downloading...  $percent%"
                v.primary.text = "Downloading..."; v.primary.alpha = 0.5f; v.primary.isEnabled = false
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

        val cCard = Color.parseColor("#18211E")
        val cLine = Color.parseColor("#29372F")
        val cText = Color.parseColor("#EDF1EA")
        val cMuted = Color.parseColor("#A3AEA5")
        val cAccent = Color.parseColor("#3D8062")
        val cBg = Color.parseColor("#101715")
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
        if (must) card.addView(tv("This update is required to keep using Vidro.", 13f, Color.parseColor("#E0B15A")), lp(full, wrap, 12))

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
                State.DOWNLOADING -> { }
            }
        }
        view = V(bar, status, primary, later)
        dlg = d
        d.show()
        d.window?.setLayout((a.resources.displayMetrics.widthPixels * 0.9f).toInt(), WindowManager.LayoutParams.WRAP_CONTENT)
        render()
    }
}
