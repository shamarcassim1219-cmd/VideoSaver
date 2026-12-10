package com.shamar.videosaver

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.TextView
import android.widget.Toast
import kotlin.math.abs

/** A small round "V" button over other apps. Copy a link in TikTok / Facebook / Instagram, tap the button, the download page opens. */
class BubbleService : Service() {
    companion object {
        private const val CH = "bubble"
        var inst: BubbleService? = null
            private set
        fun isOn(c: Context) = c.getSharedPreferences("vidro", Context.MODE_PRIVATE).getBoolean("bubble_on", false)

        /** The button is switched on but the phone stopped it (battery saver, app swiped away, restart...): bring it back. */
        fun ensure(c: Context) {
            if (!isOn(c)) return
            if (AppUpdater.mustUpdateNow(c)) {
                // a forced update is outstanding: do not bring the button back, and turn the toggle off
                c.getSharedPreferences("vidro", Context.MODE_PRIVATE).edit().putBoolean("bubble_on", false).apply()
                try { c.getSystemService(android.app.job.JobScheduler::class.java)?.cancel(7803) } catch (e: Exception) { }
                try { inst?.stopSelf() } catch (e: Exception) { }
                return
            }
            try { watch(c) } catch (e: Exception) { }
            if (inst != null || !Settings.canDrawOverlays(c)) return
            try { c.startForegroundService(Intent(c, BubbleService::class.java)) } catch (e: Exception) { }
        }

        /** A check every 15 minutes that brings the button back if the phone stopped it. */
        fun watch(c: Context) {
            val js = c.getSystemService(android.app.job.JobScheduler::class.java) ?: return
            if (js.getPendingJob(7803) != null) return
            js.schedule(android.app.job.JobInfo.Builder(7803, android.content.ComponentName(c, BubbleWatchJob::class.java))
                .setPeriodic(15 * 60 * 1000L).setPersisted(true).build())
        }

        /** Asks once to let Vidro run in the background, so the phone does not stop the button. */
        fun askBattery(a: Activity) {
            val pm = a.getSystemService(android.os.PowerManager::class.java)
            if (pm.isIgnoringBatteryOptimizations(a.packageName)) return
            try {
                a.startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, android.net.Uri.parse("package:" + a.packageName)))
            } catch (e: Exception) {
                try { a.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) } catch (x: Exception) { }
            }
        }

        /** Turns the button on (asks for the "show over other apps" permission first when needed) or off. */
        fun toggle(a: Activity) {
            val sp = a.getSharedPreferences("vidro", Context.MODE_PRIVATE)
            if (isOn(a)) {
                sp.edit().putBoolean("bubble_on", false).apply()
                a.stopService(Intent(a, BubbleService::class.java))
                try { a.getSystemService(android.app.job.JobScheduler::class.java)?.cancel(7803) } catch (e: Exception) { }
                Toast.makeText(a, "Floating button off", Toast.LENGTH_SHORT).show()
                return
            }
            if (AppUpdater.mustUpdateNow(a)) {
                Toast.makeText(a, "Update Vidro first to use the floating button", Toast.LENGTH_LONG).show()
                return
            }
            if (!Settings.canDrawOverlays(a)) {
                Toast.makeText(a, "Allow \"Display over other apps\" for Vidro, then turn it on again", Toast.LENGTH_LONG).show()
                a.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:" + a.packageName)))
                return
            }
            sp.edit().putBoolean("bubble_on", true).apply()
            a.startForegroundService(Intent(a, BubbleService::class.java))
            watch(a)
            askBattery(a)
            if (AutoShareService.inst == null) {
                a.darkConfirm("Copy the link for you?",
                    "Turn on \"Vidro auto copy link\" in Accessibility. Then tapping the button while a video plays taps Share and Copy link for you. " +
                        "Without it, copy the link yourself and tap the button.", "Open settings", "Not now", false) {
                    a.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                }
            } else {
                Toast.makeText(a, "Floating button on. Tap it while a video plays.", Toast.LENGTH_LONG).show()
                val m = Build.MANUFACTURER.lowercase()
                if (m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") || m.contains("oppo") || m.contains("vivo") || m.contains("realme")) {
                    a.darkConfirm("Let the button open the app",
                        "On this phone, allow \"Display pop-up windows while running in the background\" for Vidro. Without it the app cannot open by itself when you tap the button.",
                        "Open settings", "Not now", false) {
                        try {
                            a.startActivity(Intent("miui.intent.action.APP_PERM_EDITOR").setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity").putExtra("extra_pkgname", a.packageName))
                        } catch (e: Exception) {
                            a.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:" + a.packageName)))
                        }
                    }
                }
            }
        }
    }

    private var view: android.widget.FrameLayout? = null
    private lateinit var wm: WindowManager
    private lateinit var lp: WindowManager.LayoutParams
    private var busy = false
    private var lastUrl = ""

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    /** The app was swiped away from recent apps: some phones stop the button with it, so it comes back a moment later. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        if (!isOn(this)) return
        try {
            val pi = PendingIntent.getForegroundService(this, 46, Intent(this, BubbleService::class.java), PendingIntent.FLAG_IMMUTABLE)
            val am = getSystemService(android.app.AlarmManager::class.java)
            val at = android.os.SystemClock.elapsedRealtime() + 1500
            // an exact alarm may start a foreground service from the background (USE_EXACT_ALARM is in the manifest)
            try { am.setExactAndAllowWhileIdle(android.app.AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pi) }
            catch (e: SecurityException) { am.set(android.app.AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pi) }
        } catch (e: Exception) { }
    }

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH, "Floating button", NotificationManager.IMPORTANCE_MIN))
        val stop = PendingIntent.getActivity(this, 5, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n = Notification.Builder(this, CH)
            .setSmallIcon(R.drawable.ic_stat_vidro)
            .setContentTitle("Vidro floating button is on")
            .setContentText("Tap it while a video plays to download it")
            .setContentIntent(stop)
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(41, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            else startForeground(41, n)
        } catch (e: Exception) { stopSelf(); return }   // the phone did not allow it now: no crash, the 15-minute check brings the button back
        if (!Settings.canDrawOverlays(this)) { stopSelf(); return }
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        inst = this
        show()
    }

    private fun show() {
        val d = resources.displayMetrics.density
        val size = (56 * d).toInt()
        val icon = android.widget.ImageView(this).apply {
            setImageDrawable(packageManager.getApplicationIcon(packageName))
            scaleType = android.widget.ImageView.ScaleType.CENTER_CROP
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.WHITE) }
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
            clipToOutline = true
        }
        val v = android.widget.FrameLayout(this).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.WHITE); setStroke((2 * d).toInt(), Color.parseColor("#34C759")) }
            val pad = (3 * d).toInt()
            setPadding(pad, pad, pad, pad)
            elevation = 8 * d
            addView(icon, android.widget.FrameLayout.LayoutParams(-1, -1))
        }
        lp = WindowManager.LayoutParams(
            size, size, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            val sp = getSharedPreferences("vidro", Context.MODE_PRIVATE)
            x = sp.getInt("bubble_x", resources.displayMetrics.widthPixels - size)
            y = sp.getInt("bubble_y", (resources.displayMetrics.heightPixels * 0.35f).toInt())
        }
        // "drag down to turn off": a small circle appears at the bottom middle of the screen while dragging;
        // drop the button on it and the floating button turns itself off, like a chat-head remove zone.
        val removeSize = (72 * d).toInt()
        val removeBg = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#CC222222")) }
        val remove = TextView(this).apply {
            text = "✕"
            textSize = 22f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            background = removeBg
        }
        val removeLp = WindowManager.LayoutParams(
            removeSize, removeSize, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT
        ).apply { gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL; y = (28 * d).toInt() }
        var removeShown = false
        fun showRemove() { if (!removeShown) { removeShown = true; try { wm.addView(remove, removeLp) } catch (x: Exception) { } } }
        fun hideRemove() { if (removeShown) { removeShown = false; removeBg.setColor(Color.parseColor("#CC222222")); remove.scaleX = 1f; remove.scaleY = 1f; try { wm.removeView(remove) } catch (x: Exception) { } } }
        fun overRemove(): Boolean {
            if (!removeShown) return false
            val loc = IntArray(2); try { remove.getLocationOnScreen(loc) } catch (x: Exception) { return false }
            val cx = lp.x + size / 2; val cy = lp.y + size / 2
            val pad = 20 * d
            return cx >= loc[0] - pad && cx <= loc[0] + removeSize + pad && cy >= loc[1] - pad && cy <= loc[1] + removeSize + pad
        }
        fun turnOff() {
            getSharedPreferences("vidro", Context.MODE_PRIVATE).edit().putBoolean("bubble_on", false).apply()
            try { getSystemService(android.app.job.JobScheduler::class.java)?.cancel(7803) } catch (x: Exception) { }
            Toast.makeText(this, "Floating button off", Toast.LENGTH_SHORT).show()
            stopSelf()
        }
        var sx = 0f; var sy = 0f; var ox = 0; var oy = 0; var moved = false
        v.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { sx = e.rawX; sy = e.rawY; ox = lp.x; oy = lp.y; moved = false; v.scaleX = 0.9f; v.scaleY = 0.9f }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - sx; val dy = e.rawY - sy
                    if (abs(dx) > 12 * d || abs(dy) > 12 * d) moved = true
                    if (moved) {
                        lp.x = ox + dx.toInt(); lp.y = oy + dy.toInt(); try { wm.updateViewLayout(v, lp) } catch (x: Exception) { }
                        showRemove()
                        if (overRemove()) {
                            removeBg.setColor(Color.parseColor("#D9FF3B30")); remove.scaleX = 1.25f; remove.scaleY = 1.25f
                            v.scaleX = 0.7f; v.scaleY = 0.7f
                        } else {
                            removeBg.setColor(Color.parseColor("#CC222222")); remove.scaleX = 1f; remove.scaleY = 1f
                            v.scaleX = 0.9f; v.scaleY = 0.9f
                        }
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    v.scaleX = 1f; v.scaleY = 1f
                    if (moved) {
                        val drop = overRemove()
                        hideRemove()
                        if (drop && e.action == MotionEvent.ACTION_UP) { turnOff(); return@setOnTouchListener true }
                        // stick to the nearest side
                        val w = resources.displayMetrics.widthPixels
                        lp.x = if (lp.x + size / 2 < w / 2) 0 else w - size
                        try { wm.updateViewLayout(v, lp) } catch (x: Exception) { }
                        getSharedPreferences("vidro", Context.MODE_PRIVATE).edit().putInt("bubble_x", lp.x).putInt("bubble_y", lp.y).apply()
                    } else { hideRemove(); if (e.action == MotionEvent.ACTION_UP) tapped() }
                }
            }
            true
        }
        try { wm.addView(v, lp); view = v } catch (e: Exception) { stopSelf() }
    }

    private fun working(on: Boolean) {
        val v = view ?: return
        v.animate().cancel()
        if (on) v.animate().rotationBy(3600f).setDuration(10_000).setInterpolator(android.view.animation.LinearInterpolator()).start()
        else v.rotation = 0f
    }

    /** Tap: Share > Copy link is tapped in the other app (when the helper is on), then the copied link is downloaded. */
    private fun tapped() {
        if (busy) return
        if (AppUpdater.mustUpdateNow(this)) {
            getSharedPreferences("vidro", Context.MODE_PRIVATE).edit().putBoolean("bubble_on", false).apply()
            try { getSystemService(android.app.job.JobScheduler::class.java)?.cancel(7803) } catch (e: Exception) { }
            Toast.makeText(this, "Update Vidro to keep using the floating button", Toast.LENGTH_LONG).show()
            stopSelf()
            return
        }
        busy = true
        working(true)
        val auto = AutoShareService.inst
        // a WhatsApp status is open: save that status instead of looking for a link
        val pkg = auto?.foreground()
        if (StatusQuick.isWhatsApp(pkg)) {
            kotlin.concurrent.thread {
                val r = StatusQuick.saveViewed(applicationContext, pkg!!)
                view?.post {
                    busy = false; working(false)
                    when (r) {
                        "ok" -> Toast.makeText(this, "Status saved to Downloads/VideoSaver/Status", Toast.LENGTH_SHORT).show()
                        "noaccess" -> {
                            Toast.makeText(this, "Allow the WhatsApp status folder once in Status saver", Toast.LENGTH_LONG).show()
                            startActivity(Intent(this, StatusActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        }
                        else -> Toast.makeText(this, "Open the status first, then tap the button", Toast.LENGTH_SHORT).show()
                    }
                }
            }
            return
        }
        if (auto == null) {
            readClip { t -> busy = false; working(false); if (t == null) openClip() else handle(t, quiet = false, fresh = false) }
            return
        }
        auto.grab { ok ->
            var tries = 0
            fun attempt() {
                readClip { t ->
                    val u = Regex("https?://\\S+").find(t ?: "")?.value
                    if (ok && (u == null || u == lastUrl) && ++tries < 4) { view?.postDelayed({ attempt() }, 400); return@readClip }
                    busy = false; working(false)
                    if (t == null) { openClip(); return@readClip }
                    handle(t, quiet = false, fresh = ok && u != lastUrl)
                }
            }
            attempt()
        }
    }

    /** Called by the helper when the person taps "Copy link" in another app. */
    fun copiedInOtherApp() {
        if (busy) return
        readClip { t -> if (t == null) openClip() else handle(t, quiet = true, fresh = true) }
    }

    private fun handle(text: String?, quiet: Boolean, fresh: Boolean) {
        val url = Regex("https?://\\S+").find(text ?: "")?.value
        if (url == null || (!fresh && url == lastUrl)) {
            if (!quiet) Toast.makeText(this,
                if (AutoShareService.inst == null) "Tap Share > Copy link in the video first, then tap the button"
                else "Could not get this video's link. Tap Share > Copy link, then tap the button", Toast.LENGTH_LONG).show()
            return
        }
        lastUrl = url
        // the link goes to the app's download page, is looked up there and downloaded by itself
        Toast.makeText(this, "Getting the video...", Toast.LENGTH_SHORT).show()
        openDownloadPage(url)
    }

    /**
     * Opens the app on the "Paste link" page with the link filled in (it searches and downloads by itself).
     * Some phones (Xiaomi, Oppo, Vivo...) do not let a button over other apps open a screen. When the app did not
     * come up, a notification is shown: one tap opens the same page.
     */
    private fun openDownloadPage(url: String) {
        val i = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url).putExtra("auto_page", true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val t0 = System.currentTimeMillis()
        try { startActivity(i) } catch (e: Exception) { }
        view?.postDelayed({
            if (MainActivity.autoAt >= t0) return@postDelayed
            try {
                val nm = getSystemService(NotificationManager::class.java)
                nm.createNotificationChannel(NotificationChannel("bubble_open", "Tap to download", NotificationManager.IMPORTANCE_HIGH))
                val pi = PendingIntent.getActivity(this, 47, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val n = Notification.Builder(this, "bubble_open")
                    .setSmallIcon(R.drawable.ic_stat_vidro)
                    .setContentTitle("Tap to download this video")
                    .setContentText(url.take(80))
                    .setContentIntent(pi)
                    .setFullScreenIntent(pi, true)
                    .setAutoCancel(true)
                    .build()
                nm.notify(48, n)
            } catch (e: Exception) { }
            Toast.makeText(this, "Tap the notification to download. To open it by itself, allow \"Display pop-up windows while running in the background\" for Vidro in the phone settings.", Toast.LENGTH_LONG).show()
        }, 1800)
    }

    /**
     * Android lets an app read the copied text only while one of its windows has focus. The button's own window
     * takes focus for a moment (no screen opens, so it also works on phones that block pop-up screens), reads, and lets go.
     */
    private fun readClip(cb: (String?) -> Unit) {
        val v = view
        if (v == null) { cb(null); return }
        var fired = false
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
        lateinit var l: android.view.ViewTreeObserver.OnWindowFocusChangeListener
        val finish = {
            if (!fired) {
                fired = true
                try { v.viewTreeObserver.removeOnWindowFocusChangeListener(l) } catch (e: Exception) { }
                val t = try { cm.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this)?.toString() } catch (e: Exception) { null }
                lp.flags = lp.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                try { wm.updateViewLayout(v, lp) } catch (e: Exception) { }
                cb(t)
            }
        }
        l = android.view.ViewTreeObserver.OnWindowFocusChangeListener { has -> if (has) v.postDelayed({ finish() }, 80) }
        v.viewTreeObserver.addOnWindowFocusChangeListener(l)
        lp.flags = lp.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()
        try { wm.updateViewLayout(v, lp) } catch (e: Exception) { }
        v.requestFocus()
        v.postDelayed({ finish() }, 900)
    }

    /** Fallback when the button could not read the copied link itself: a see-through screen reads it. */
    private fun openClip() {
        startActivity(Intent(this, BubbleClipActivity::class.java).putExtra("auto_best", true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION))
    }

    override fun onDestroy() {
        if (inst === this) inst = null
        view?.let { try { wm.removeView(it) } catch (e: Exception) { } }
        view = null
        super.onDestroy()
    }
}

/**
 * See-through screen opened by the floating button. Android lets an app read the copied text only while one of its
 * screens has focus, so this screen takes focus for a moment, reads the link and hands it to the download page.
 */
class BubbleClipActivity : Activity() {
    private var done = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setBackgroundDrawableResource(android.R.color.transparent)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || done) return
        done = true
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = cm.primaryClip
        val text = if (clip != null && clip.itemCount > 0) clip.getItemAt(0).coerceToText(this).toString() else ""
        val url = Regex("https?://\\S+").find(text)?.value
        if (url == null) {
            if (!intent.getBooleanExtra("quiet", false)) Toast.makeText(this, "Copy a video link first (Share > Copy link)", Toast.LENGTH_LONG).show()
        } else {
            startActivity(Intent(this, MainActivity::class.java)
                .setAction(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url)
                .putExtra("auto_page", intent.getBooleanExtra("auto_best", true))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP))
        }
        finish()
        overridePendingTransition(0, 0)
    }
}

/** Runs every 15 minutes while the floating button is on: brings it back if the phone stopped it. */
class BubbleWatchJob : android.app.job.JobService() {
    override fun onStartJob(p: android.app.job.JobParameters): Boolean {
        BubbleService.ensure(applicationContext)
        return false
    }

    override fun onStopJob(p: android.app.job.JobParameters): Boolean = true
}
