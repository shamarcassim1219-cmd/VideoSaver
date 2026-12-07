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
        fun isOn(c: Context) = c.getSharedPreferences("vidro", Context.MODE_PRIVATE).getBoolean("bubble_on", false)

        /** Turns the button on (asks for the "show over other apps" permission first when needed) or off. */
        fun toggle(a: Activity) {
            val sp = a.getSharedPreferences("vidro", Context.MODE_PRIVATE)
            if (isOn(a)) {
                sp.edit().putBoolean("bubble_on", false).apply()
                a.stopService(Intent(a, BubbleService::class.java))
                Toast.makeText(a, "Floating button off", Toast.LENGTH_SHORT).show()
                return
            }
            if (!Settings.canDrawOverlays(a)) {
                Toast.makeText(a, "Allow \"Display over other apps\" for Vidro, then turn it on again", Toast.LENGTH_LONG).show()
                a.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:" + a.packageName)))
                return
            }
            sp.edit().putBoolean("bubble_on", true).apply()
            a.startForegroundService(Intent(a, BubbleService::class.java))
            if (AutoShareService.inst == null) {
                a.darkConfirm("Copy the link for you?",
                    "Turn on \"Vidro auto copy link\" in Accessibility. Then tapping the button while a video plays taps Share and Copy link for you. " +
                        "Without it, copy the link yourself and tap the button.", "Open settings", "Not now", false) {
                    a.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                }
            } else Toast.makeText(a, "Floating button on. Tap it while a video plays.", Toast.LENGTH_LONG).show()
        }
    }

    private var view: TextView? = null
    private lateinit var wm: WindowManager

    override fun onBind(i: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH, "Floating button", NotificationManager.IMPORTANCE_MIN))
        val stop = PendingIntent.getActivity(this, 5, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n = Notification.Builder(this, CH)
            .setSmallIcon(R.drawable.ic_stat_vidro)
            .setContentTitle("Vidro floating button is on")
            .setContentText("Copy a video link, then tap the button")
            .setContentIntent(stop)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) startForeground(41, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(41, n)
        if (!Settings.canDrawOverlays(this)) { stopSelf(); return }
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        show()
    }

    private fun show() {
        val d = resources.displayMetrics.density
        val size = (54 * d).toInt()
        val v = TextView(this).apply {
            text = "V"
            textSize = 22f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#34C759")); setStroke((2 * d).toInt(), Color.WHITE) }
            elevation = 8 * d
        }
        val lp = WindowManager.LayoutParams(
            size, size, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            val sp = getSharedPreferences("vidro", Context.MODE_PRIVATE)
            x = sp.getInt("bubble_x", resources.displayMetrics.widthPixels - size)
            y = sp.getInt("bubble_y", (resources.displayMetrics.heightPixels * 0.35f).toInt())
        }
        var sx = 0f; var sy = 0f; var ox = 0; var oy = 0; var moved = false
        v.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { sx = e.rawX; sy = e.rawY; ox = lp.x; oy = lp.y; moved = false; v.alpha = 0.8f }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - sx; val dy = e.rawY - sy
                    if (abs(dx) > 12 * d || abs(dy) > 12 * d) moved = true
                    if (moved) { lp.x = ox + dx.toInt(); lp.y = oy + dy.toInt(); try { wm.updateViewLayout(v, lp) } catch (x: Exception) { } }
                }
                MotionEvent.ACTION_UP -> {
                    v.alpha = 1f
                    if (moved) {
                        // stick to the nearest side
                        val w = resources.displayMetrics.widthPixels
                        lp.x = if (lp.x + size / 2 < w / 2) 0 else w - size
                        try { wm.updateViewLayout(v, lp) } catch (x: Exception) { }
                        getSharedPreferences("vidro", Context.MODE_PRIVATE).edit().putInt("bubble_x", lp.x).putInt("bubble_y", lp.y).apply()
                    } else {
                        val auto = AutoShareService.inst
                        if (auto == null) openClip()
                        else {
                            v.text = "\u2026"
                            auto.grab { ok ->
                                v.text = "V"
                                if (!ok) Toast.makeText(this, "Could not tap Copy link here. Using the link you copied.", Toast.LENGTH_SHORT).show()
                                openClip()
                            }
                        }
                    }
                }
            }
            true
        }
        try { wm.addView(v, lp); view = v } catch (e: Exception) { stopSelf() }
    }

    private fun openClip() {
        startActivity(Intent(this, BubbleClipActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION))
    }

    override fun onDestroy() {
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
        } else if (intent.getBooleanExtra("auto_best", true) && QuickDownloadService.isSocial(url)) {
            // downloads in the background in the best quality; the app does not open
            QuickDownloadService.start(this, url)
            if (!intent.getBooleanExtra("quiet", false)) Toast.makeText(this, "Downloading in the best quality...", Toast.LENGTH_SHORT).show()
        } else {
            startActivity(Intent(this, MainActivity::class.java)
                .setAction(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url)
                .putExtra("auto_best", intent.getBooleanExtra("auto_best", true))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP))
        }
        finish()
        overridePendingTransition(0, 0)
    }
}
