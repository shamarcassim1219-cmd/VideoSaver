package com.shamar.videosaver

import android.accessibilityservice.AccessibilityService
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Android lets no app switch Airplane mode. With the permission the person gives in Accessibility, this does what a finger would do: opens the
 * phone's own Airplane mode page, taps the switch, waits, taps it again and goes back. Nothing else: every other page is left unread (see [root]).
 */
class SteadyTouch : AccessibilityService() {
    companion object {
        @Volatile var me: SteadyTouch? = null
        fun airplane(c: Context) = Settings.Global.getInt(c.contentResolver, Settings.Global.AIRPLANE_MODE_ON, 0) == 1
        fun allowed(c: Context): Boolean {
            val l = Settings.Secure.getString(c.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
            val own = ComponentName(c, SteadyTouch::class.java)
            return l.split(':').any { ComponentName.unflattenFromString(it) == own }
        }
        private val WORDS = Regex("air ?plane|flight mode|aeroplane|අහස් ?යානා|ගුවන් ?යානා|விமான", RegexOption.IGNORE_CASE)
        private const val ALERT = "steady_alert"
        private const val ALERT_ID = 777006
    }

    private val main = Handler(Looper.getMainLooper())
    private var busy = false

    override fun onServiceConnected() {
        me = this
        // the phone or the app was closed in the middle, and Airplane mode is still on because of us: off again
        if (Steady.prefs(this).getBoolean("flying", false)) { if (airplane(this)) off { back() } else fly(false) }
    }
    override fun onUnbind(i: Intent?): Boolean { me = null; return false }
    override fun onDestroy() { me = null; super.onDestroy() }
    override fun onAccessibilityEvent(e: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    private fun fly(on: Boolean) = Steady.prefs(this).edit().putBoolean("flying", on).commit()

    private val page = Intent(Settings.ACTION_AIRPLANE_MODE_SETTINGS)
    private val home: String by lazy { try { page.resolveActivity(packageManager)?.packageName } catch (_: Exception) { null } ?: "com.android.settings" }
    /** The page on the screen, only when it is the phone's own settings. */
    private fun root(): AccessibilityNodeInfo? = try { rootInActiveWindow?.takeIf { it.packageName?.toString() == home } } catch (_: Exception) { null }

    private val names: List<String> by lazy {
        val out = ArrayList<String>()
        try {
            val r = packageManager.getResourcesForApplication(home)
            for (k in listOf("airplane_mode", "airplane_mode_title", "flight_mode")) { val id = r.getIdentifier(k, "string", home); if (id != 0) out.add(r.getString(id).trim()) }
        } catch (_: Exception) {}
        out.filter { it.length > 2 }
    }
    private fun named(n: AccessibilityNodeInfo): Boolean {
        val t = (n.text ?: n.contentDescription)?.toString()?.trim() ?: return false
        return t.length < 60 && (names.any { t.equals(it, true) } || WORDS.containsMatchIn(t))
    }

    private fun all(n: AccessibilityNodeInfo?, out: ArrayList<AccessibilityNodeInfo> = ArrayList(), deep: Int = 0): ArrayList<AccessibilityNodeInfo> {
        if (n == null || deep > 40 || out.size > 900) return out
        out.add(n)
        for (i in 0 until n.childCount) try { all(n.getChild(i), out, deep + 1) } catch (_: Exception) {}
        return out
    }
    private fun toggles(n: AccessibilityNodeInfo) = n.isCheckable || n.className?.toString()?.let { it.endsWith("Switch") || it.endsWith("SwitchCompat") || it.endsWith("ToggleButton") || it.endsWith("SlidingButton") } == true

    /** Taps the switch that stands in the same row as the words "Airplane mode". */
    private fun tap(): Boolean {
        val l = all(root())
        for (x in l.filter { named(it) }) {
            var row: AccessibilityNodeInfo? = x
            for (up in 0..4) {
                val r = row ?: break
                val s = all(r).filter { toggles(it) }
                if (s.size > 1) break                 // too far up: other rows are in here too
                if (s.size == 1) {
                    if (s[0].isClickable && s[0].performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true
                    var c: AccessibilityNodeInfo? = s[0]
                    for (k in 0..5) { if (c == null) break; if (c.isClickable && c.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true; c = c.parent }
                    break
                }
                row = r.parent
            }
        }
        return false
    }
    private fun scroll() = all(root()).firstOrNull { it.isScrollable }?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD) == true

    private fun open() = try { startActivity(Intent(page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION or Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS or Intent.FLAG_ACTIVITY_CLEAR_TASK)); true } catch (_: Exception) { false }

    /** Taps until Airplane mode is [want]; [done] with what came of it. */
    private fun make(want: Boolean, ms: Long, done: (Boolean) -> Unit) {
        val end = SystemClock.elapsedRealtime() + ms
        var tapped = 0L; var looked = 0; var scrolls = 0
        val r = object : Runnable {
            override fun run() {
                val t = SystemClock.elapsedRealtime()
                if (airplane(this@SteadyTouch) == want) return done(true)
                if (t > end) return done(false)
                if (t - tapped > 2500) {               // the phone needs a moment to follow a tap
                    if (tap()) tapped = t
                    else if (root() != null && ++looked % 8 == 0 && scrolls < 4) { scrolls++; scroll() }
                    else if (root() == null && ++looked % 16 == 0) open()
                }
                main.postDelayed(this, 200)
            }
        }
        r.run()
    }

    private fun off(done: (Boolean) -> Unit) {
        if (root() == null) open()
        make(false, 20_000) { ok ->
            if (ok) fly(false) else alert()
            done(ok)
        }
    }

    private fun back() {
        fun go(n: Int) { if (root() != null && n < 3) { performGlobalAction(GLOBAL_ACTION_BACK); main.postDelayed({ go(n + 1) }, 450) } }
        go(0)
    }

    /** Airplane mode on, three seconds, off. On the main thread. */
    fun refresh(done: (Boolean) -> Unit) {
        if (busy || airplane(this)) return done(false)
        busy = true
        fly(true)
        if (!open()) { busy = false; fly(false); return done(false) }
        make(true, 9000) { on ->
            if (!on) {
                fly(false); back(); busy = false; done(false)
                return@make
            }
            main.postDelayed({ off { ok -> back(); busy = false; done(ok) } }, 3000)
        }
    }

    /** It could not be switched off again: the person has to know, at once. */
    private fun alert() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel(ALERT, "SteadyNet alerts", NotificationManager.IMPORTANCE_HIGH))
            @Suppress("DEPRECATION") val b = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this, ALERT) else android.app.Notification.Builder(this)
            nm.notify(ALERT_ID, b.setSmallIcon(R.drawable.ic_stat_msbot).setContentTitle("Turn off Airplane mode").setContentText("Tap here and switch it off.").setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(this, 75, Intent(page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)).build())
        } catch (_: Exception) {}
    }
}
