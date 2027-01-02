package com.shamar.videosaver

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Outline
import android.graphics.PixelFormat
import android.graphics.Point
import android.media.AudioManager
import android.media.audiofx.Equalizer
import android.media.projection.MediaProjectionManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.Executors

/** Game Mode while a game is open: the round button, the panel, the numbers on top, the sign in the middle, macros, recording. */
class GameService : Service() {
    companion object {
        @Volatile var me: GameService? = null
        private const val NOTE = 777010
        private const val CH = "game_mode"
        private const val WARN = "game_mode_done"
        fun start(c: Context, game: String) { val i = Intent(c, GameService::class.java).putExtra("game", game); if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i) }
        /** Left behind by a game that ended badly: everything goes back to normal. */
        fun repair(c: Context) { val u = GameStore.undo(c); if (u.isEmpty() || me != null) return; GameAccess.connect(c) { ok -> if (ok) GameAccess.sh(u) { if (it != null && me == null) GameStore.undone(c) } } }
    }

    var game = ""; private set
    private var name = ""
    private val main = Handler(Looper.getMainLooper())
    private val net = Executors.newSingleThreadExecutor()
    private lateinit var wm: WindowManager
    private var ball: GameBall? = null
    private var tip: View? = null
    private var panel: View? = null
    private var page = ""
    private var bar: TextView? = null
    private var cross: GameCross? = null
    private var lens: GameLens? = null
    private var lensBox: View? = null
    private var card: View? = null
    private var cover: View? = null
    private var rec: GameRecorder? = null
    private var dot: TextView? = null
    private val keys = HashMap<String, GameBall>()
    private val places = HashMap<View, WindowManager.LayoutParams>()
    private var eq: Equalizer? = null
    private var eqKind = 0

    private var began = 0L; private var battery0 = -1; private var hot = false; private var rested = 0L; private var seen = 0L; private var hidden = false
    private var ping = -1; private var fps = -1; private var temp = 0f; private var battery = 0
    private val temps = ArrayList<Float>(); private val pings = ArrayList<Int>(); private val rates = ArrayList<Int>(); private var videos = 0; private var tick = 0

    private fun dp(v: Number) = GameLook.dp(this, v)
    private fun t(en: String, si: String, ta: String) = when (GameStore.prefs(this).getString("lang", "en")) { "si" -> si; "ta" -> ta; else -> en }
    override fun onBind(i: Intent?): IBinder? = null

    // ---------------- start and end ----------------
    override fun onCreate() { super.onCreate(); me = this; wm = getSystemService(WINDOW_SERVICE) as WindowManager }

    override fun onStartCommand(i: Intent?, f: Int, id: Int): Int {
        front(false)
        if (i?.action == "end" || i == null) { end(); return START_NOT_STICKY }
        val g = i.getStringExtra("game") ?: ""
        if (!Settings.canDrawOverlays(this) || g.isEmpty()) { stopSelf(); return START_NOT_STICKY }
        if (began != 0L && g != game) keepSession()
        if (began == 0L || g != game) {
            game = g
            name = try { packageManager.getApplicationLabel(packageManager.getApplicationInfo(g, 0)).toString() } catch (_: Exception) { g }
            began = System.currentTimeMillis(); battery0 = -1; rested = began; seen = began; temps.clear(); pings.clear(); rates.clear(); videos = 0; hot = false; nets.clear(); last.clear(); stuck0 = Steady.stucks; seqs = Steady.seq; told = 0L
            main.removeCallbacks(beat); main.post(beat)
        }
        front(false)
        if (ball == null) makeBall()
        GameAccess.connect(this) { ok -> if (ok && me === this) { GameAccess.undo(GameStore.undo(this)); if (GameStore.bool(this, "silence") && GameStore.can(this, "silence")) silence(true); line() } }
        line(); draw()
        return START_NOT_STICKY
    }

    private fun front(capture: Boolean) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel(CH, "Game Mode", NotificationManager.IMPORTANCE_LOW))
        @Suppress("DEPRECATION") val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CH) else Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_stat_msbot).setContentTitle("Game Mode").setContentText(name.ifEmpty { "On" }).setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 81, Intent(this, MainActivity::class.java).putExtra("route", "game").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            .addAction(Notification.Action.Builder(null, t("End", "නවත්වන්න", "முடி"), PendingIntent.getService(this, 82, Intent(this, GameService::class.java).setAction("end"), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)).build())
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(NOTE, b.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE or if (capture) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else 0)
            else if (Build.VERSION.SDK_INT >= 29 && capture) startForeground(NOTE, b.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            else startForeground(NOTE, b.build())
        } catch (e: Exception) { android.util.Log.w("ZonaraGame", "front", e) }
    }

    private fun keepSession() {
        val ms = System.currentTimeMillis() - began
        if (began == 0L || ms < 20_000) return
        fun cut(l: List<Number>, n: Int) = if (l.size <= n) l else (0 until n).map { l[it * l.size / n] }
        GameStore.session(this, JSONObject().put("game", game).put("name", name).put("at", began).put("ms", ms).put("battery", if (battery0 < 0) 0 else (battery0 - battery).coerceAtLeast(0))
            .put("temps", JSONArray(cut(temps, 24).map { Math.round(it.toFloat() * 10) / 10.0 })).put("top", (temps.maxOrNull() ?: 0f).toDouble()).put("ping", if (pings.isEmpty()) -1 else pings.sorted()[pings.size / 2]).put("fps", if (rates.isEmpty()) -1 else rates.average().toInt()).put("videos", videos)
            .put("nets", JSONArray(worst(nets, 40))).put("lost", if (nets.isEmpty()) -1 else Math.round(nets.count { it < 0 } * 100f / nets.size)).put("jitter", wobble(nets)).put("stuck", (Steady.stucks - stuck0).coerceAtLeast(0)))
    }

    fun end() {
        keepSession(); began = 0L
        main.removeCallbacksAndMessages(null)
        rec?.finish(); closeLens()
        GameAccess.stop()
        try { eq?.release() } catch (_: Exception) {}; eq = null
        Steady.matchOff(this); boost(false)
        val u = GameStore.undo(this)
        if (u.isNotEmpty()) GameAccess.sh(u) { if (it != null) { GameStore.undone(this); GameAccess.undo("") } }
        for (v in places.keys.toList()) off(v)
        ball = null; panel = null; bar = null; cross = null; card = null; cover = null; dot = null; tip = null; keys.clear()
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        stopSelf()
    }
    override fun onDestroy() { if (began != 0L) end(); me = null; super.onDestroy() }

    // ---------------- windows ----------------
    private fun size(): Point { val p = Point(); @Suppress("DEPRECATION") wm.defaultDisplay.getRealSize(p); return p }

    private fun on(v: View, w: Int, h: Int, x: Int, y: Int, touch: Boolean, more: WindowManager.LayoutParams.() -> Unit = {}): WindowManager.LayoutParams {
        @Suppress("DEPRECATION") val type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else WindowManager.LayoutParams.TYPE_PHONE
        var f = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED
        if (!touch) f = f or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        val p = WindowManager.LayoutParams(w, h, x, y, type, f, PixelFormat.TRANSLUCENT).apply {
            gravity = Gravity.TOP or Gravity.START
            if (Build.VERSION.SDK_INT >= 28) layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= 30) WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS else WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            // Android 12 and newer let a finger through to the game only when what lies over it is a little see-through
            if (!touch && Build.VERSION.SDK_INT >= 31) alpha = .78f
            more()
        }
        try { wm.addView(v, p); places[v] = p } catch (e: Exception) { android.util.Log.w("ZonaraGame", "window", e) }
        return p
    }
    private fun off(v: View?) { if (v == null) return; places.remove(v) ?: return; try { wm.removeViewImmediate(v) } catch (_: Exception) {} }
    private fun upd(v: View) { try { wm.updateViewLayout(v, places[v] ?: return) } catch (_: Exception) {} }

    override fun onConfigurationChanged(n: Configuration) {
        super.onConfigurationChanged(n); turned()
    }

    private val laid = Point() // the screen for which everything was put in its place
    /** The screen was turned, or has another size. Android 10 does not always tell, so the beat looks too. */
    private fun turned() {
        closePanel(); off(card); card = null; if (cover != null) { off(cover); cover = null; ball?.visibility = View.VISIBLE }
        main.postDelayed({ if (me === this && began != 0L) { off(ball); ball = null; makeBall(); for (k in keys.values) off(k); keys.clear(); off(bar); bar = null; off(cross); cross = null; if (lens != null) closeLens(); off(dot); dot = null; draw() } }, 250)
    }

    /** Everything that lies on the screen follows the settings. */
    fun draw() {
        if (began == 0L) return
        val s = size()
        // the numbers on top
        if (shows("stats") && bar == null) bar = GameLook.words(this, "", 12f, GameLook.TEXT, true).apply { background = GameLook.round(0xE6141415.toInt(), dp(14).toFloat()); setPadding(dp(13), dp(6), dp(13), dp(6)); on(this, -2, -2, 0, dp(4), false) { gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL } }
        else if (!shows("stats") && bar != null) { off(bar); bar = null }
        numbers()
        // the sign in the middle
        if (shows("cross")) {
            val d = dp(18 + GameStore.int(this, "crossSize") * .5f)
            if (cross == null) cross = GameCross(this).also { on(it, d, d, (s.x - d) / 2, (s.y - d) / 2, false) }
            val mx = GameStore.int(this, "crossX"); val my = GameStore.int(this, "crossY")
            cross!!.apply { kind = GameStore.int(this@GameService, "crossStyle"); color = GameLook.CROSS[GameStore.int(this@GameService, "crossColor").coerceIn(0, GameLook.CROSS.size - 1)]; invalidate() }
            places[cross!!]?.let { it.width = d; it.height = d; it.x = (s.x - d) / 2 + mx; it.y = (s.y - d) / 2 + my }; upd(cross!!)
        } else { off(cross); cross = null }
        // the buttons of the macros
        val l = GameStore.macros(this, game).filter { it.optBoolean("on", true) && GameStore.can(this, if (it.optString("kind") == "combo") "combo" else "macro") }
        for (k in keys.keys.toList()) if (l.none { it.optString("id") == k }) { off(keys.remove(k)) }
        for (m in l) if (keys[m.optString("id")] == null) macroKey(m, s)
        hide(hidden)
    }

    private fun hide(h: Boolean) {
        hidden = h
        val v = if (h) View.GONE else View.VISIBLE
        for (x in listOf(ball, bar, cross, lensBox) + keys.values) x?.visibility = v
        if (h) closePanel()
    }

    // ---------------- once a second ----------------
    private val beat = object : Runnable {
        override fun run() {
            if (began == 0L) return
            if (ball != null && size() != laid) turned()
            main.postDelayed(this, 1000)
            tick++
            val b = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            if (b != null) { temp = b.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) / 10f; battery = b.getIntExtra(BatteryManager.EXTRA_LEVEL, 0) * 100 / b.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1); if (battery0 < 0) battery0 = battery }
            if (tick % 20 == 1 && temps.size < 2000) temps.add(temp)
            if (Steady.match && Steady.running) { if (Steady.seq != seqs) { seqs = Steady.seq; came(Steady.ping) }; stuckNow() }
            else if (tick % 3 == 1) net.execute { val p = measure(); main.post { came(p) } }
            if (GameAccess.ready) { if (!hidden) GameAccess.work.execute { val x = frames(); main.post { fps = x; if (x > 0 && rates.size < 9000) rates.add(x); numbers() } }; if (tick % 3 == 0) watch() } else fps = -1
            if (page == "net") netLook?.invoke()
            numbers(); warm(); rest()
            rec?.let { r -> val n = (System.currentTimeMillis() - r.started) / 1000; if (dot == null) dot = GameLook.words(this@GameService, "", 11f, GameLook.RED, true).apply { background = GameLook.round(0xE6141415.toInt(), dp(12).toFloat()); setPadding(dp(10), dp(5), dp(10), dp(5)); on(this, -2, -2, dp(10), dp(6), false) }; dot?.text = "● ${n / 60}:${"%02d".format(n % 60)}" }
        }
    }

    private fun numbers() {
        val v = bar ?: return
        v.text = listOfNotNull(if (fps >= 0) "$fps fps" else null, if (ping >= 0) "$ping ms" else "- ms", "${Math.round(temp)}°", "$battery%").joinToString("    ")
        v.setTextColor(if (hot) GameLook.RED else GameLook.TEXT)
    }

    /** How long a knock on two big servers takes: the line itself, not the server of the game. */
    private fun measure(): Int {
        var best = -1
        for (h in listOf("1.1.1.1", "8.8.8.8")) try { Socket().use { s -> val a = System.nanoTime(); s.connect(InetSocketAddress(h, 443), 2000); val ms = ((System.nanoTime() - a) / 1_000_000).toInt().coerceAtLeast(1); if (best < 0 || ms < best) best = ms } } catch (_: Exception) {}
        return best
    }

    private var layer = ""; private var layerAt = 0L
    /** Frames the game really put on the screen in the last second. */
    private fun frames(): Int {
        val now = System.currentTimeMillis()
        if (layer.isEmpty() || now - layerAt > 10_000) {
            layerAt = now
            val l = (GameAccess.sh("dumpsys SurfaceFlinger --list | grep -F '$game'") ?: return -1).lines().map { x -> x.trim().let { if (it.startsWith("RequestedLayerState{")) it.removePrefix("RequestedLayerState{").substringBefore(" parentId=").removeSuffix("}") else it } }.filter { it.isNotEmpty() && !it.contains("Background for") && !it.contains("Bounds for") && !it.contains("ActivityRecord") && !it.contains("Splash") && "'" !in it }
            layer = l.firstOrNull { it.startsWith("SurfaceView") && it.contains("BLAST") } ?: l.firstOrNull { it.startsWith("SurfaceView") } ?: l.firstOrNull { it.startsWith(game) || it.contains(" $game/") || it.contains("$game/") } ?: ""
        }
        if (layer.isEmpty()) return -1
        val t = (GameAccess.sh("dumpsys SurfaceFlinger --latency '$layer'") ?: return -1).lines().drop(1).mapNotNull { it.trim().split(Regex("\\s+")).getOrNull(1)?.toLongOrNull() }.filter { it in 1 until Long.MAX_VALUE }
        val end = t.maxOrNull() ?: return -1
        if (System.nanoTime() - end > 1_500_000_000L) return 0
        return t.count { end - it < 1_000_000_000L }.let { if (t.size >= 120 && it == t.size) { val first = t.minOrNull()!!; if (end > first) ((t.size - 1) * 1_000_000_000L / (end - first)).toInt() else it } else it }
    }

    /** Is the game still in front? Then the button is there, else it goes away; after ten minutes the game is over. */
    private fun watch() {
        GameAccess.sh("dumpsys activity activities | grep -m1 -E 'topResumedActivity|mResumedActivity|ResumedActivity'") { r ->
            if (r.isNullOrBlank() || began == 0L || r.startsWith("error")) return@sh
            val here = r.contains("$game/") || r.contains(GameAskActivity::class.java.simpleName) || r.contains("com.android.systemui") || r.contains("permissioncontroller")
            if (here) { seen = System.currentTimeMillis(); if (hidden) { hidden = false; hide(false); draw() } }
            else { if (!hidden && System.currentTimeMillis() - seen > 2500 && cover == null) hide(true); if (System.currentTimeMillis() - seen > 600_000 && rec == null) end() }
        }
    }

    private fun warm() {
        if (!GameStore.bool(this, "heat") || !GameStore.can(this, "heat")) { hot = false; return }
        val at = GameStore.int(this, "heatAt")
        if (!hot && temp >= at) { hot = true; say("heat", t("The phone is hot: ${Math.round(temp)}°", "Phone එක රත් වෙලා: ${Math.round(temp)}°", "Phone சூடாக உள்ளது: ${Math.round(temp)}°"), t("Lower the graphics or take a short break.", "Graphics අඩු කරන්න, නැත්නම් පොඩි විවේකයක් ගන්න.", "Graphics-ஐக் குறைக்கவும் அல்லது சிறிது ஓய்வெடுக்கவும்.")) }
        else if (hot && temp < at - 2) hot = false
    }
    private fun rest() {
        val m = GameStore.int(this, "rest"); if (m <= 0 || !GameStore.can(this, "rest")) { rested = System.currentTimeMillis(); return }
        if (System.currentTimeMillis() - rested >= m * 60_000L) { rested = System.currentTimeMillis(); say("rest", t("Break time", "විවේක වෙලාව", "ஓய்வு நேரம்"), t("You played $m minutes. Look away from the screen for a moment.", "විනාඩි ${m}ක් සෙල්ලම් කළා. ටිකක් තිරයෙන් ඈත බලන්න.", "$m நிமிடம் விளையாடினீர்கள். சிறிது திரையிலிருந்து விலகிப் பாருங்கள்.")) }
    }

    // ---------------- the round button ----------------
    private fun makeBall() {
        size().let { laid.set(it.x, it.y) }
        val s = size(); val d = dp(46); val left = GameStore.prefs(this).getBoolean("ballLeft", true)
        val b = GameBall(this, "Z", true, { dx, dy, over -> val v = ball; val p = v?.let { places[it] }
            if (v != null && p != null) { val z = size(); p.x = (p.x + dx).coerceIn(-d / 4, z.x - d * 3 / 4); p.y = (p.y + dy).coerceIn(0, z.y - d)
                if (over) { val l = p.x + d / 2 < z.x / 2; p.x = if (l) dp(4) else z.x - d - dp(4); GameStore.prefs(this).edit().putBoolean("ballLeft", l).putInt("s_ball", p.y * 100 / z.y).apply() }
                upd(v) } }, { off(tip); tip = null; if (panel == null) openPanel("") else closePanel() }, true)
        ball = b
        val y = (s.y * GameStore.int(this, "ball") / 100).coerceIn(0, s.y - d)
        on(b, d, d, if (left) dp(4) else s.x - d - dp(4), y, true)
        // once: what the button is for
        if (!GameStore.prefs(this).getBoolean("coach", false)) {
            GameStore.prefs(this).edit().putBoolean("coach", true).apply()
            tip = GameLook.words(this, t("Tap Z for your tools", "Tools වලට Z ඔබන්න", "Tools-க்கு Z-ஐ அழுத்தவும்"), 14f, GameLook.INK, true).apply { background = GameLook.pearl(dp(16).toFloat()); setPadding(dp(14), dp(10), dp(14), dp(10)); setOnClickListener { off(this); tip = null }; on(this, -2, -2, if (left) dp(56) else s.x - dp(230), y + dp(4), true) }
            main.postDelayed({ off(tip); tip = null }, 9000)
        }
    }

    // ---------------- a card with a message ----------------
    private fun say(icon: String, title: String, text: String = "", ms: Long = 4500, buttons: List<Pair<String, () -> Unit>> = emptyList()) {
        off(card)
        val v = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; background = GameLook.round(GameLook.BG, dp(24).toFloat()); setPadding(dp(14), dp(12), dp(16), dp(12))
            addView(FrameLayout(context).apply { background = GameLook.pearl(dp(14).toFloat()); addView(GameIcon(context, icon, GameLook.INK), FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER)) }, LinearLayout.LayoutParams(dp(38), dp(38)))
            addView(LinearLayout(context).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(12), 0, 0, 0); addView(GameLook.words(context, title, 14f, GameLook.TEXT, true)); if (text.isNotEmpty()) addView(GameLook.words(context, text, 12f, GameLook.SUB).apply { maxWidth = dp(230); setPadding(0, dp(3), 0, 0); tag = "text" }) }, LinearLayout.LayoutParams(-2, -2, 1f))
            for ((n, f) in buttons) addView(GameLook.words(context, n, 13f, GameLook.INK, true).apply { background = GameLook.pearl(dp(16).toFloat()); setPadding(dp(14), dp(9), dp(14), dp(9)); maxLines = 1; setOnClickListener { off(card); card = null; f() } }, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(10) })
        }
        card = v
        v.measure(0, 0) // Android makes a window of its own width too narrow for words and a button
        on(v, minOf(v.measuredWidth + dp(2), size().x - dp(24)), -2, 0, dp(40), true) { gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL; if (buttons.isEmpty()) { flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE; if (Build.VERSION.SDK_INT >= 31) alpha = .78f } }
        v.alpha = 0f; v.translationY = -dp(20).toFloat(); v.animate().alpha(1f).translationY(0f).setDuration(220).start()
        main.postDelayed({ if (card === v) { off(v); card = null } }, ms)
    }
    private fun needs() {
        closePanel()
        say("lock", t("Needs Shizuku", "Shizuku ඕන", "Shizuku தேவை"), t("Zonara shows you how, step by step.", "කරන විදිහ Zonara පෙන්වනවා.", "Zonara படிப்படியாகக் காட்டும்."), 8000, listOf(t("Show me", "පෙන්වන්න", "காட்டு") to { open("game:access") }))
    }
    private fun open(route: String) { try { startActivity(Intent(this, MainActivity::class.java).putExtra("route", route).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)) } catch (_: Exception) {} }

    // ---------------- the panel ----------------
    private fun closePanel() { off(panel); panel = null; page = ""; netLook = null }

    fun openPanel(p: String) {
        page = p
        val s = size(); val wide = s.x > s.y; val free = p == "cross"   // the sign in the middle has to be seen while it is chosen
        val w = if (wide && free) minOf(dp(372), s.x / 2 - dp(58) - dp(40)).coerceAtLeast(dp(230)) else minOf(s.x - dp(20), dp(if (wide) 372 else 340))
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = GameLook.round(GameLook.BG, dp(30).toFloat()); setPadding(dp(14), dp(13), dp(14), dp(13)) }
        val title = when (p) { "sound" -> t("Game sound", "Game එකේ සද්දේ", "Game ஒலி"); "hz" -> t("Refresh rate", "Refresh rate", "Refresh rate"); "size" -> t("Screen size", "Screen size", "Screen size"); "cross" -> t("Crosshair", "Crosshair", "Crosshair"); "macro" -> t("Macros", "Macros", "Macros"); "net" -> t("Network", "Network", "Network"); "rest" -> t("Break time", "විවේක වෙලාව", "ஓய்வு நேரம்"); else -> name }
        box.addView(LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            if (p.isNotEmpty()) addView(round("back") { openPanel("") })
            addView(GameLook.words(context, title, 16f, GameLook.TEXT, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(dp(if (p.isEmpty()) 5 else 11), 0, dp(8), 0) }, LinearLayout.LayoutParams(0, -2, 1f))
            if (p.isEmpty()) { val m = (System.currentTimeMillis() - began) / 60000; addView(GameLook.words(context, if (m < 60) "$m min" else "${m / 60} h ${m % 60} min", 12f, GameLook.SUB).apply { setPadding(0, 0, dp(10), 0) }); addView(GameLook.words(context, t("End", "නවත්වන්න", "முடி"), 12.5f, GameLook.INK, true).apply { background = GameLook.pearl(dp(15).toFloat()); setPadding(dp(14), dp(8), dp(14), dp(8)); setOnClickListener { end() } }) }
        }, LinearLayout.LayoutParams(-1, -2))
        val inside = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(0, dp(12), 0, 0) }
        when (p) { "sound" -> sound(inside); "hz" -> hz(inside); "size" -> sizes(inside); "cross" -> crosses(inside); "macro" -> macros(inside); "rest" -> rests(inside); "net" -> lines(inside); else -> tiles(inside, if (wide) 5 else 4) }
        val scroll = object : ScrollView(this) { override fun onMeasure(a: Int, b: Int) = super.onMeasure(a, View.MeasureSpec.makeMeasureSpec((size().y * .74f).toInt(), View.MeasureSpec.AT_MOST)) }.apply { isVerticalScrollBarEnabled = false; addView(inside) }
        box.addView(scroll, LinearLayout.LayoutParams(-1, -2))
        // a tap beside the panel closes it. When only the page changes the window stays, else everything would blink
        val old = panel as? FrameLayout; old?.removeAllViews()
        val back = (old ?: FrameLayout(this)).apply { setOnClickListener { closePanel() }; val left = GameStore.prefs(context).getBoolean("ballLeft", true); box.isClickable = true; addView(box, FrameLayout.LayoutParams(w, -2, (if (!wide && free) Gravity.BOTTOM else Gravity.CENTER_VERTICAL) or if (!wide) Gravity.CENTER_HORIZONTAL else if (left) Gravity.START else Gravity.END).apply { if (wide) { leftMargin = dp(58); rightMargin = dp(58) } else bottomMargin = if (free) dp(44) else 0 }) }
        if (old != null) return
        panel = back
        on(back, s.x, s.y, 0, 0, true)
        if (p.isEmpty()) { box.alpha = 0f; box.scaleX = .94f; box.scaleY = .94f; box.animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(160).start() }
        // the button stays above the panel
        ball?.let { b -> places[b]?.let { lp -> try { wm.removeView(b); wm.addView(b, lp) } catch (_: Exception) {} } }
    }
    private fun round(icon: String, f: () -> Unit) = FrameLayout(this).apply { background = GameLook.round(GameLook.CARD, dp(17).toFloat()); addView(GameIcon(context, icon, GameLook.PEARL), FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER)); layoutParams = LinearLayout.LayoutParams(dp(34), dp(34)); contentDescription = icon; setOnClickListener { f() } }

    private class Tool(val id: String, val icon: String, val name: String, val on: Boolean, val shell: Boolean, val tip: String, val go: () -> Unit)
    private fun tools(): List<Tool> {
        val a = this
        return listOf(
            Tool("record", if (rec != null) "stop" else "record", if (rec != null) t("Stop", "නවත්වන්න", "நிறுத்து") else t("Record", "Record", "Record"), rec != null, false, t("Records the screen and the sound of the game. It is saved in Movies/Zonara.", "Screen එකයි game එකේ සද්දෙයි record කරනවා. Movies/Zonara වල save වෙනවා.", "திரையும் game ஒலியும் பதிவாகும். Movies/Zonara-இல் சேமிக்கப்படும்.")) { record() },
            Tool("shot", "shot", t("Screenshot", "Screenshot", "Screenshot"), false, true, t("Saves a picture of the screen in Pictures/Zonara.", "Screen එකේ photo එකක් Pictures/Zonara වල save කරනවා.", "திரையின் படம் Pictures/Zonara-இல் சேமிக்கப்படும்.")) { shot() },
            Tool("macro", "macro", t("Macro", "Macro", "Macro"), keys.isNotEmpty(), true, t("One button that taps some places for you, one after the other.", "එක button එකක් ඔබුවාම තැන් කිහිපයක් පිළිවෙලට tap වෙනවා.", "ஒரு button பல இடங்களை வரிசையாக அழுத்தும்.")) { openPanel("macro") },
            Tool("combo", "combo", t("Combo", "Combo", "Combo"), false, true, t("Records your fingers once and plays them again.", "ඔයාගේ touches එක පාරක් record කරලා ආයේ play කරනවා.", "உங்கள் touches-ஐ ஒருமுறை பதிவு செய்து மீண்டும் இயக்கும்.")) { tape() },
            Tool("cross", "cross", t("Crosshair", "Crosshair", "Crosshair"), GameStore.bool(a, "cross"), false, t("A sign in the middle of the screen.", "Screen එක මැද ලකුණක් පෙන්වනවා.", "திரையின் நடுவில் ஒரு குறி.")) { if (!GameStore.bool(a, "cross")) { GameStore.set(a, "cross", true); draw() }; openPanel("cross") },
            Tool("zoom", "zoom", t("Magnifier", "Magnifier", "Magnifier"), lens != null, false, t("Shows the middle of the screen larger in a small window.", "Screen එකේ මැද ටික ලොකු කරලා පොඩි window එකක පෙන්වනවා.", "திரையின் நடுப்பகுதியைப் பெரிதாகக் காட்டும்.")) { zoom() },
            Tool("silence", "silence", t("Silence", "Silence", "Silence"), silent, true, t("No messages drop down over the game. They wait in the top panel.", "Game එක උඩට messages වැටෙන්නේ නෑ. උඩ panel එකේ තියෙනවා.", "Game மீது messages வராது. மேல் panel-இல் இருக்கும்.")) { silence(!silent); openPanel("") },
            Tool("clean", "clean", t("Clean RAM", "RAM clean", "RAM clean"), false, true, t("Closes other apps that wait in the background.", "පිටිපස්සේ තියෙන අනිත් apps වහනවා.", "பின்னணியில் உள்ள மற்ற apps-ஐ மூடும்.")) { clean() },
            Tool("sound", "sound", t("Sound", "සද්දේ", "ஒலி"), eqKind != 0, false, t("Volume, and a sound that fits the game.", "Volume එකයි, game එකට ගැළපෙන සද්දෙයි.", "Volume, மற்றும் game-க்கு ஏற்ற ஒலி.")) { openPanel("sound") },
            Tool("hz", "hz", t("Refresh rate", "Refresh rate", "Refresh rate"), hzNow > 0, true, t("How often the screen draws in a second. Higher is smoother and uses more battery.", "Screen එක තත්පරේකට අඳින වාර ගාන. වැඩි වෙද්දී smooth, battery වැඩියෙන් යනවා.", "ஒரு நொடியில் திரை வரையும் முறை. அதிகம் என்றால் smooth, battery அதிகம் செலவாகும்.")) { openPanel("hz") },
            Tool("size", "size", t("Screen size", "Screen size", "Screen size"), sized, true, t("Fewer pixels make the game lighter. Stretch makes things wider.", "Pixels අඩු වෙද්දී game එක සැහැල්ලුයි. Stretch එකෙන් දේවල් පළල් වෙනවා.", "குறைந்த pixels என்றால் game இலகுவாகும். Stretch அகலமாக்கும்.")) { openPanel("size") },
            Tool("dns", "dns", "DNS", dns, true, t("Cloudflare finds addresses faster. It does not change the ping of the game.", "Addresses ඉක්මනට හොයනවා (Cloudflare). Game එකේ ping එක වෙනස් වෙන්නේ නෑ.", "முகவரிகளை வேகமாகக் கண்டறியும். Game ping மாறாது.")) { dns(!dns); openPanel("") },
            Tool("net", "net", t("Network", "Network", "Network"), Steady.match, false, t("Keeps the network awake, and shows how good it is.", "Network එක sleep වෙන්න නොදී තියාගන්නවා. ඒක කොහොමද කියලත් පෙන්වනවා.", "Network-ஐ விழித்திருக்க வைத்து அதன் நிலையைக் காட்டும்.")) { openPanel("net") },
            Tool("rest", "rest", t("Break", "විවේකය", "ஓய்வு"), GameStore.int(a, "rest") > 0, false, t("Tells you when you played long enough.", "ගොඩක් වෙලා සෙල්ලම් කළාම කියනවා.", "நீண்ட நேரம் விளையாடினால் சொல்லும்.")) { openPanel("rest") },
            Tool("stats", "stats", t("Numbers", "අගයන්", "எண்கள்"), GameStore.bool(a, "stats"), false, t("FPS, internet ping, heat and battery on top of the screen. FPS needs Shizuku.", "FPS, internet ping, heat, battery උඩින් පෙන්වනවා. FPS වලට Shizuku ඕන.", "FPS, internet ping, வெப்பம், battery. FPS-க்கு Shizuku தேவை.")) { GameStore.set(a, "stats", !GameStore.bool(a, "stats")); draw(); openPanel("") }
        )
    }
    private fun tiles(v: LinearLayout, n: Int) {
        var row: LinearLayout? = null
        val l = tools().filter { GameStore.rule(this, it.id) != "off" }
        for ((i, x) in l.withIndex()) {
            if (i % n == 0) { row = LinearLayout(this); v.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(10) }) }
            val pay = !GameStore.can(this, x.id); val no = pay || (x.shell && !GameAccess.ready)
            row!!.addView(GameTile(this, x.icon, x.name, x.on, no, { if (pay) buy(x.icon, x.name) else if (no) needs() else x.go() }, { closePanel(); say(x.icon, x.name, x.tip, 7000) }), LinearLayout.LayoutParams(0, -2, 1f))
        }
        val more = l.size % n; if (more != 0) repeat(n - more) { row!!.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f)) }
        hint(v, t("Hold a tool to see what it does", "Tool එකක් ඔබාගෙන ඉන්න, මොකටද කියලා පේනවා", "ஒரு tool-ஐ அழுத்திப் பிடித்தால் விளக்கம் வரும்"))
    }
    private fun hint(v: LinearLayout, s: String) = v.addView(GameLook.words(this, s, 11.5f, GameLook.SUB).apply { gravity = Gravity.CENTER; setLineSpacing(0f, 1.15f); setPadding(dp(4), dp(2), dp(4), dp(2)) }, LinearLayout.LayoutParams(-1, -2))
    private fun chips(v: LinearLayout, l: List<Pair<String, Boolean>>, f: (Int) -> Unit) {
        var row: LinearLayout? = null; val n = if (l.size > 4) 3 else l.size.coerceAtLeast(1)
        for ((i, x) in l.withIndex()) {
            if (i % n == 0) { row = LinearLayout(this); v.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) }) }
            row!!.addView(GameLook.words(this, x.first, 13f, if (x.second) GameLook.INK else GameLook.TEXT, true).apply { gravity = Gravity.CENTER; maxLines = 1; background = if (x.second) GameLook.pearl(dp(17).toFloat()) else GameLook.round(GameLook.CARD, dp(17).toFloat()); setPadding(dp(4), dp(12), dp(4), dp(12)); setOnClickListener { f(i) } }, LinearLayout.LayoutParams(0, -2, 1f).apply { if (i % n > 0) leftMargin = dp(8) })
        }
        val more = l.size % n; if (more != 0) repeat(n - more) { row!!.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f).apply { leftMargin = dp(8) }) }
    }
    private fun slide(v: LinearLayout, now: Int, max: Int, f: (Int) -> Unit) = v.addView(SeekBar(this).apply { this.max = max; progress = now; progressTintList = android.content.res.ColorStateList.valueOf(GameLook.PEARL); progressBackgroundTintList = android.content.res.ColorStateList.valueOf(GameLook.SUB); thumbTintList = android.content.res.ColorStateList.valueOf(GameLook.PEARL); setPadding(dp(14), dp(8), dp(14), dp(12)); setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener { override fun onProgressChanged(s: SeekBar?, n: Int, u: Boolean) { if (u) f(n) }; override fun onStartTrackingTouch(s: SeekBar?) {}; override fun onStopTrackingTouch(s: SeekBar?) {} }) }, LinearLayout.LayoutParams(-1, -2))

    // ---------------- the tools ----------------
    private fun sound(v: LinearLayout) {
        val am = getSystemService(AUDIO_SERVICE) as AudioManager
        slide(v, am.getStreamVolume(AudioManager.STREAM_MUSIC), am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)) { try { am.setStreamVolume(AudioManager.STREAM_MUSIC, it, 0) } catch (_: Exception) {} }
        val l = listOf(t("Normal", "සාමාන්‍ය", "இயல்பு"), t("Clear", "පැහැදිලි", "தெளிவு"), t("Bass", "Bass", "Bass"))
        chips(v, l.mapIndexed { i, s -> s to (i == eqKind) }) { tune(it); openPanel("sound") }
        hint(v, t("Clear lifts the high sounds, Bass the low ones. Some phones do not allow it.", "Clear එකෙන් උස සද්ද, Bass එකෙන් පහළ සද්ද වැඩි වෙනවා. සමහර phones ඉඩ දෙන්නේ නෑ.", "Clear உயர் ஒலிகளை, Bass தாழ் ஒலிகளை உயர்த்தும். சில phones அனுமதிக்காது."))
    }
    private fun tune(k: Int) {
        try {
            if (k == 0) { eq?.release(); eq = null; eqKind = 0; return }
            val e = eq ?: Equalizer(0, 0).also { eq = it }
            val (lo, hi) = e.bandLevelRange.let { it[0] to it[1] }
            for (i in 0 until e.numberOfBands) { val hz = e.getCenterFreq(i.toShort()) / 1000; val g = if (k == 1) (if (hz in 1500..8000) .6f else if (hz < 150) -.3f else .1f) else (if (hz < 300) .6f else 0f); e.setBandLevel(i.toShort(), (if (g >= 0) hi * g else -lo * g).toInt().toShort()) }
            e.enabled = true; eqKind = k
        } catch (e: Exception) { eq = null; eqKind = 0; say("sound", t("This phone does not allow it", "මේ phone එක ඉඩ දෙන්නේ නෑ", "இந்த phone அனுமதிக்காது")) }
    }

    // ---------------- the network ----------------
    private val nets = ArrayList<Int>(); private val last = ArrayDeque<Int>()   // -1 = nothing came back
    private var seqs = 0; private var stuck0 = 0; private var told = 0L; private var badAt = 0L; private var netLook: (() -> Unit)? = null
    private var air: android.net.wifi.WifiManager.WifiLock? = null
    private fun came(p: Int) {
        ping = p; if (p > 0 && pings.size < 12_000) pings.add(p); if (nets.size < 12_000) nets.add(p)
        last.addLast(p); while (last.size > 40) last.removeFirst()
        numbers()
    }
    /** How much one answer differs from the one before, on average. */
    private fun wobble(l: List<Int>): Int { val x = l.filter { it > 0 }; return if (x.size < 2) -1 else Math.round(x.zipWithNext { a, b -> Math.abs(a - b) }.average()).toInt() }
    /** In each part of the game the worst moment: a middle value would hide what was felt. */
    private fun worst(l: List<Int>, n: Int): List<Int> = if (l.size <= n) l.toList() else (0 until n).map { i -> val a = l.subList(i * l.size / n, (i + 1) * l.size / n); if (a.any { it < 0 }) -1 else a.maxOrNull() ?: -1 }
    private fun shows(k: String) = GameStore.bool(this, k) && GameStore.can(this, k)

    /** What is switched on for the network begins (again). */
    private fun line() {
        if (began == 0L) return
        if (shows2("steady", "net")) Steady.matchOn(this) else Steady.matchOff(this)
        boost(shows2("boost", "wifi"))
        if (GameAccess.ready && shows2("saver", "data") != saving) saver(!saving)
    }
    private fun shows2(k: String, rule: String) = GameStore.bool(this, k) && GameStore.can(this, rule)
    /** The admin changed what is free, or the app a setting. */
    fun ruled() { if (began != 0L) { line(); draw() } }

    /** Wi-Fi goes to sleep between two packets to save battery; while this is held it does not. */
    private fun boost(on: Boolean) {
        try {
            if (on && air == null) { val w = applicationContext.getSystemService(WIFI_SERVICE) as android.net.wifi.WifiManager
                @Suppress("DEPRECATION") air = w.createWifiLock(if (Build.VERSION.SDK_INT >= 29) android.net.wifi.WifiManager.WIFI_MODE_FULL_LOW_LATENCY else android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF, "zonara:game").apply { setReferenceCounted(false); acquire() } }
            if (!on) { air?.release(); air = null }
        } catch (e: Exception) { android.util.Log.w("ZonaraGame", "wifi", e); air = null }
    }

    private var saving = false
    /** Android's own Data Saver: apps behind the game wait with mobile data. The game, Zonara and the chosen apps go on. */
    private fun saver(on: Boolean) {
        saving = on
        if (!on) return back("saver")
        GameAccess.sh("cmd netpolicy get restrict-background; cmd netpolicy list restrict-background-whitelist") { o ->
            if (o == null || !o.contains("status", true)) { saving = false; return@sh }
            val first = try { JSONObject(GameStore.prefs(this).getString("undo", "{}")!!).optString("saver") } catch (_: Exception) { "" }
            if (first.isEmpty() && o.lines().first().contains("enabled")) return@sh   // the person uses it all the time: not touched
            val has = Regex("\\d{5,}").findAll(o.lines().drop(1).joinToString(" ")).map { it.value }.toSet()
            val stay = (listOf(packageName, game) + GameStore.stay(this)).mapNotNull { try { packageManager.getApplicationInfo(it, 0).uid.toString() } catch (_: Exception) { null } }.distinct().filter { it !in has }
            change("saver", stay.joinToString("") { "cmd netpolicy add restrict-background-whitelist $it; " } + "cmd netpolicy set restrict-background true",
                first.ifEmpty { "cmd netpolicy set restrict-background false" + stay.joinToString("") { "; cmd netpolicy remove restrict-background-whitelist $it" } })
        }
    }

    /** Nothing comes through for some seconds: a new line is offered, never made by itself in a game. */
    private fun stuckNow() {
        val bad = Steady.state == "stuck" || Steady.state == "none"
        if (!bad) { badAt = 0L; if (told > 0 && System.currentTimeMillis() - told > 60_000) told = 0L; return }
        if (badAt == 0L) badAt = System.currentTimeMillis()
        if (System.currentTimeMillis() - badAt < 4000) return   // from Wi-Fi to mobile data there is nothing for a moment
        if (told != 0L || cover != null || hidden || !GameStore.can(this, "stuck")) return
        told = System.currentTimeMillis()
        val title = t("The network is stuck", "Network එක හිරවෙලා", "Network சிக்கியுள்ளது")
        if (SteadyAssist.allowed(this) && Steady.pro(this)) say("net", title, t("Refresh makes a new line. The net is gone for some seconds.", "Refresh එකෙන් අලුත් line එකක් ගන්නවා. තත්පර කිහිපයක් net නැති වෙනවා.", "Refresh புதிய இணைப்பை உருவாக்கும். சில வினாடிகள் net இருக்காது."), 12_000, listOf("Refresh" to { renew() }))
        else say("net", title, t("It usually comes back by itself.", "ගොඩක් වෙලාවට ඉබේම හරි යනවා.", "பெரும்பாலும் தானாகவே சரியாகும்."), 5000)
    }
    private fun renew() { closePanel(); if (SteadyService.me?.refresh(true) != true) say("net", t("It did not work. Try again.", "හරි ගියේ නෑ. ආයේ බලන්න.", "சரியாகவில்லை. மீண்டும் முயலவும்.")) }

    private fun lines(v: LinearLayout) {
        val state = GameLook.words(this, "", 15f, GameLook.TEXT, true); v.addView(state, LinearLayout.LayoutParams(-1, -2).apply { leftMargin = dp(4); bottomMargin = dp(8) })
        val wave = GameWave(this); v.addView(wave, LinearLayout.LayoutParams(-1, dp(44)).apply { bottomMargin = dp(10) })
        val row = LinearLayout(this); val num = ArrayList<TextView>()
        for (n in listOf("Ping", t("Changes", "වෙනස් වෙන", "மாற்றம்"), t("Lost", "නැති වුණ", "இழப்பு"))) row.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; background = GameLook.round(GameLook.CARD, dp(16).toFloat()); setPadding(0, dp(8), 0, dp(8))
            addView(GameLook.words(context, "-", 14.5f, GameLook.TEXT, true).also { num.add(it); it.gravity = Gravity.CENTER }); addView(GameLook.words(context, n, 11f, GameLook.SUB).apply { gravity = Gravity.CENTER })
        }, LinearLayout.LayoutParams(0, -2, 1f).apply { if (num.size > 1) leftMargin = dp(8) })
        v.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(10) })
        netLook = {
            val l = last.toList(); val near = l.takeLast(20); val ok = near.filter { it > 0 }; val mid = if (ok.isEmpty()) -1 else ok.average().toInt(); val w = wobble(near); val lost = if (near.isEmpty()) -1 else near.count { it < 0 } * 100 / near.size
            wave.l = l; num[0].text = if (mid < 0) "-" else "$mid ms"; num[1].text = if (w < 0) "-" else "$w ms"; num[2].text = if (lost < 0) "-" else "$lost%"
            state.text = when { l.size < 4 -> t("Looking…", "බලනවා…", "பார்க்கிறது…"); mid < 0 || mid > 180 || w > 60 || lost >= 10 -> t("The network is weak", "Network එක හොඳ නෑ", "Network பலவீனம்"); mid > 90 || w > 25 || lost >= 3 -> t("The network is so-so", "Network එක මධ්‍යමයි", "Network சுமார்"); else -> t("The network is good", "Network එක හොඳයි", "Network நன்றாக உள்ளது") }
        }
        netLook?.invoke()
        fun turn(key: String, rule: String, name: String, shell: Boolean) {
            if (GameStore.rule(this, rule) == "off") return
            val pay = !GameStore.can(this, rule); val lock = pay || (shell && !GameAccess.ready); val on = GameStore.bool(this, key) && !lock
            v.addView(LinearLayout(this).apply {
                gravity = Gravity.CENTER_VERTICAL; background = GameLook.round(GameLook.CARD, dp(18).toFloat()); setPadding(dp(14), dp(7), dp(8), dp(7))
                addView(GameLook.words(context, name, 13.5f, if (lock) GameLook.SUB else GameLook.TEXT, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(GameLook.words(context, if (pay) "Pro" else if (lock) "Shizuku" else if (on) "On" else "Off", 12f, if (on) GameLook.INK else GameLook.SUB, true).apply { background = if (on) GameLook.pearl(dp(14).toFloat()) else GameLook.round(0xFF3A3A3E.toInt(), dp(14).toFloat()); setPadding(dp(14), dp(8), dp(14), dp(8)) })
                contentDescription = key
                setOnClickListener { if (pay) buy("net", name) else if (lock) needs() else { GameStore.set(context, key, !on); line(); openPanel("net") } }
            }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
        }
        turn("steady", "net", t("Keep it awake", "Sleep වෙන්න නොදී තියන්න", "விழித்திருக்க வை"), false)
        turn("saver", "data", t("Other apps wait (mobile data)", "අනිත් apps නවත්තන්න (mobile data)", "மற்ற apps காத்திருக்கும் (mobile data)"), true)
        turn("boost", "wifi", t("Faster Wi-Fi answers", "Wi-Fi ඉක්මන් කරන්න", "வேகமான Wi-Fi"), false)
        if (GameStore.can(this, "stuck") && SteadyAssist.allowed(this) && Steady.pro(this)) chips(v, listOf(t("Refresh the network", "Network එක refresh කරන්න", "Network-ஐ refresh செய்") to false)) { renew() }
        hint(v, t("This is your line to the internet, not the server of the game.", "මේ ඔයාගේ internet line එක. Game එකේ server එක නෙමෙයි.", "இது உங்கள் internet இணைப்பு, game server அல்ல."))
    }
    private fun buy(icon: String, name: String) { closePanel(); say(icon, name, t("This tool is in Zonara Pro.", "මේ tool එක Zonara Pro එකේ තියෙන්නේ.", "இந்த tool Zonara Pro-இல் உள்ளது."), 7000, listOf(t("See Pro", "Pro බලන්න", "Pro பார்") to { open("pro") })) }

    private var silent = false
    private fun silence(on: Boolean) {
        silent = on
        if (on) change("silence", "settings put global heads_up_notifications_enabled 0", "settings put global heads_up_notifications_enabled 1") else back("silence")
    }
    /** Changes something of the phone; [undo] is kept first, so that it always goes back. */
    private fun change(k: String, cmd: String, undo: String, done: (String?) -> Unit = {}) { GameStore.undo(this, k, undo); val all = GameStore.undo(this); GameAccess.work.execute { GameAccess.undo(all) }; GameAccess.sh(cmd, done) }
    private fun back(k: String, done: () -> Unit = {}) { val o = try { JSONObject(GameStore.prefs(this).getString("undo", "{}")!!).optString(k) } catch (_: Exception) { "" }; if (o.isEmpty()) return done(); GameAccess.sh(o) { if (it != null) { GameStore.undo(this, k, null); val all = GameStore.undo(this); GameAccess.work.execute { GameAccess.undo(all) } }; done() } }

    private fun free(): Long { val m = android.app.ActivityManager.MemoryInfo(); (getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager).getMemoryInfo(m); return m.availMem / 1048576 }
    private fun clean() {
        closePanel(); val a = free()
        GameAccess.sh("am kill-all") { main.postDelayed({ val n = free() - a; say("clean", if (n > 20) t("$n MB free again", "$n MB නිදහස් වුණා", "$n MB விடுவிக்கப்பட்டது") else t("Already clean", "දැනටමත් clean", "ஏற்கனவே clean"), t("${free()} MB are free now", "දැන් ${free()} MB තියෙනවා", "இப்போது ${free()} MB உள்ளது")) }, 1500) }
    }

    private var hzNow = 0
    private fun rates(): List<Int> = try { @Suppress("DEPRECATION") wm.defaultDisplay.supportedModes.map { Math.round(it.refreshRate) }.distinct().sorted() } catch (_: Exception) { listOf(60) }
    private fun hz(v: LinearLayout) {
        val l = rates()
        chips(v, listOf(t("Phone decides", "Auto", "Auto") to (hzNow == 0)) + l.map { "$it Hz" to (hzNow == it) }) { i ->
            if (i == 0) { hzNow = 0; back("hz") } else {
                hzNow = l[i - 1]
                GameAccess.sh("settings get system peak_refresh_rate; settings get system min_refresh_rate") { o ->
                    val p = (o ?: "").lines().map { it.trim() }; fun u(k: String, x: String?) = if (x == null || x.isEmpty() || x == "null" || !x.matches(Regex("[0-9.]+"))) "settings delete system $k" else "settings put system $k $x"
                    val first = JSONObject(GameStore.prefs(this).getString("undo", "{}")!!).optString("hz")
                    change("hz", "settings put system peak_refresh_rate $hzNow.0; settings put system min_refresh_rate $hzNow.0", first.ifEmpty { u("peak_refresh_rate", p.getOrNull(0)) + "; " + u("min_refresh_rate", p.getOrNull(1)) })
                }
            }
            openPanel("hz")
        }
        hint(v, if (l.size < 2) t("This screen has only ${l.firstOrNull() ?: 60} Hz.", "මේ screen එකේ තියෙන්නේ ${l.firstOrNull() ?: 60} Hz විතරයි.", "இந்த திரையில் ${l.firstOrNull() ?: 60} Hz மட்டுமே.") else t("The game must allow it too. It goes back when the game ends.", "Game එකත් ඉඩ දෙන්න ඕන. Game එක ඉවර වුණාම ආපහු පරණ එකට යනවා.", "Game-உம் அனுமதிக்க வேண்டும். முடிந்ததும் பழைய நிலைக்குத் திரும்பும்."))
    }

    private var sized = false; private var sizeKind = 0; private var asks = 0
    private fun sizes(v: LinearLayout) {
        chips(v, listOf(t("Normal", "සාමාන්‍ය", "இயல்பு"), t("Light", "Light", "Light"), t("Lighter", "Lighter", "Lighter"), t("Stretch", "Stretch", "Stretch")).mapIndexed { i, s -> s to (sizeKind == i) }) { resize(it) }
        hint(v, t("Everything goes back by itself when the game ends.", "Game එක ඉවර වුණාම ඉබේම සාමාන්‍ය වෙනවා.", "Game முடிந்ததும் தானாகவே இயல்பாகும்."))
    }
    private fun resize(k: Int) {
        closePanel()
        if (k == 0) { sizeKind = 0; sized = false; asks++; GameAccess.sh("rm -f /data/local/tmp/zgame_ask*"); back("size"); return }
        val no = ++asks; val ask = "/data/local/tmp/zgame_ask${System.currentTimeMillis()}"
        GameAccess.sh("wm size; wm density") { o ->
            val p = Regex("Physical size: (\\d+)x(\\d+)").find(o ?: ""); val d = Regex("Physical density: (\\d+)").find(o ?: "")
            if (p == null || d == null) { say("size", t("This phone does not allow it", "මේ phone එක ඉඩ දෙන්නේ නෑ", "இந்த phone அனுமதிக்காது")); return@sh }
            val w = p.groupValues[1].toInt(); val h = p.groupValues[2].toInt(); val q = d.groupValues[1].toInt()
            val f = if (k == 1) .8f else .66f
            fun even(x: Float) = x.toInt() / 2 * 2
            // Stretch: fewer pixels along the long side only, so that the picture is pulled wider
            val cmd = if (k == 3) "wm size ${minOf(w, h)}x${even(maxOf(w, h) * .8f)}" else "wm size ${even(w * f)}x${even(h * f)}; wm density ${(q * f).toInt()}"
            val undo = "wm size reset; wm density reset"
            sizeKind = k; sized = true
            // goes back by itself when nobody says that it is good, also when the app is gone
            change("size", "rm -f /data/local/tmp/zgame_ask*; $cmd; touch $ask; setsid sh -c 'sleep 14; if [ -f $ask ]; then rm -f $ask; $undo; fi' >/dev/null 2>&1 &", undo) {
                main.postDelayed({ var ok = false
                    say("size", t("Is it good like this?", "මේ විදිහ හොඳද?", "இது சரியா?"), t("It goes back by itself in 10 seconds.", "තත්පර 10කින් ඉබේම ආපහු යනවා.", "10 வினாடியில் தானாகவே திரும்பும்."), 11_000, listOf(t("Keep", "තියන්න", "வை") to { ok = true; GameAccess.sh("rm -f $ask") { } }))
                    main.postDelayed({ if (!ok && no == asks) { sizeKind = 0; sized = false; GameStore.undo(this, "size", null) } }, 12_500) }, 1200)
            }
        }
    }

    private var dns = false
    private fun dns(on: Boolean) {
        dns = on
        if (!on) return back("dns")
        GameAccess.sh("settings get global private_dns_mode; settings get global private_dns_specifier") { o ->
            val p = (o ?: "").lines().map { it.trim() }; val m = p.getOrNull(0) ?: ""; val s = p.getOrNull(1) ?: ""
            val u = if (m == "hostname" && s.matches(Regex("[A-Za-z0-9.-]+")) && s != "null") "settings put global private_dns_specifier $s; settings put global private_dns_mode hostname" else if (m == "off") "settings put global private_dns_mode off" else "settings put global private_dns_mode opportunistic"
            change("dns", "settings put global private_dns_specifier one.one.one.one; settings put global private_dns_mode hostname", u)
        }
    }

    private fun rests(v: LinearLayout) { val l = listOf(0, 30, 45, 60, 90, 120); chips(v, l.map { (if (it == 0) t("Off", "Off", "Off") else "$it min") to (GameStore.int(this, "rest") == it) }) { GameStore.set(this, "rest", l[it]); rested = System.currentTimeMillis(); openPanel("rest") } }

    private fun crosses(v: LinearLayout) {
        val on = GameStore.bool(this, "cross")
        chips(v, listOf(t("Off", "Off", "Off") to !on, t("On", "On", "On") to on)) { GameStore.set(this, "cross", it == 1); draw(); openPanel("cross") }
        val row = LinearLayout(this)
        for (i in 0..5) row.addView(FrameLayout(this).apply { background = GameLook.round(if (GameStore.int(context, "crossStyle") == i) 0xFF4A453C.toInt() else GameLook.CARD, dp(15).toFloat()); addView(GameCross(context).apply { kind = i; color = GameLook.PEARL; part = .7f }, FrameLayout.LayoutParams(dp(26), dp(26), Gravity.CENTER)); setOnClickListener { GameStore.set(context, "crossStyle", i); GameStore.set(context, "cross", true); draw(); openPanel("cross") } }, LinearLayout.LayoutParams(0, dp(44), 1f).apply { if (i > 0) leftMargin = dp(6) })
        v.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(10) })
        val colors = LinearLayout(this).apply { gravity = Gravity.CENTER }
        for ((i, k) in GameLook.CROSS.withIndex()) colors.addView(View(this).apply { background = GameLook.round(k, dp(13).toFloat()).apply { if (GameStore.int(context, "crossColor") == i) setStroke(dp(3), GameLook.TEXT) }; setOnClickListener { GameStore.set(context, "crossColor", i); GameStore.set(context, "cross", true); draw(); openPanel("cross") } }, LinearLayout.LayoutParams(dp(26), dp(26)).apply { leftMargin = dp(8); rightMargin = dp(8) })
        v.addView(colors, LinearLayout.LayoutParams(-1, -2))
        slide(v, GameStore.int(this, "crossSize"), 100) { GameStore.set(this, "crossSize", it); GameStore.set(this, "cross", true); draw() }
        // some games do not draw over the whole screen, so their middle is not the middle of the phone
        fun go(x: Int, y: Int) { val s = size(); GameStore.set(this, "crossX", if (x == 0 && y == 0) 0 else (GameStore.int(this, "crossX") + x).coerceIn(-s.x / 3, s.x / 3)); GameStore.set(this, "crossY", if (x == 0 && y == 0) 0 else (GameStore.int(this, "crossY") + y).coerceIn(-s.y / 3, s.y / 3)); GameStore.set(this, "cross", true); draw() }
        val moves = LinearLayout(this); val st = dp(1).coerceAtLeast(1)
        for ((i, m) in listOf(Triple("←", -st, 0), Triple("→", st, 0), Triple("↑", 0, -st), Triple("↓", 0, st), Triple(t("Middle", "මැදට", "நடு"), 0, 0)).withIndex()) moves.addView(GameLook.words(this, m.first, 14f, GameLook.TEXT, true).apply {
            gravity = Gravity.CENTER; maxLines = 1; background = GameLook.round(GameLook.CARD, dp(15).toFloat()); setPadding(0, dp(9), 0, dp(9)); setOnClickListener { go(m.second, m.third) }
            // held: it keeps going
            if (i < 4) setOnLongClickListener { b -> val r = object : Runnable { override fun run() { if (b.isPressed && b.isAttachedToWindow) { go(m.second * 3, m.third * 3); main.postDelayed(this, 40) } } }; main.post(r); true }
        }, LinearLayout.LayoutParams(0, -2, if (i == 4) 1.6f else 1f).apply { if (i > 0) leftMargin = dp(6) })
        v.addView(moves, LinearLayout.LayoutParams(-1, -2))
    }

    private fun shot() {
        closePanel(); val was = bar?.visibility ?: View.VISIBLE
        for (x in listOf(ball, bar) + keys.values) x?.visibility = View.INVISIBLE
        main.postDelayed({ GameAccess.work.execute {
            val f = GameAccess.read("screencap -p"); val u = try { f?.let { GameFiles.save(this, android.os.ParcelFileDescriptor.AutoCloseInputStream(it), "Zonara-${System.currentTimeMillis()}.png", "image/png") } } catch (e: Exception) { android.util.Log.w("ZonaraGame", "shot", e); null }
            main.post { if (began != 0L) { hide(hidden); bar?.visibility = was; say("shot", if (u != null) t("Saved in Pictures/Zonara", "Pictures/Zonara වල save වුණා", "Pictures/Zonara-இல் சேமிக்கப்பட்டது") else t("It did not work. Try again.", "හරි ගියේ නෑ. ආයේ බලන්න.", "சரியாகவில்லை. மீண்டும் முயலவும்."), "", 2500) } }
        } }, 180)
    }

    private fun ask(what: String) { closePanel(); try { startActivity(Intent(this, GameAskActivity::class.java).putExtra("what", what).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)) } catch (e: Exception) { android.util.Log.w("ZonaraGame", "ask", e) } }
    private fun record() {
        val r = rec
        if (r != null) { closePanel(); r.finish(); return }
        if (lens != null) closeLens()   // Android lends the picture of the screen only once at a time
        ask("record")
    }
    private fun zoom() { if (lens != null) { closeLens(); openPanel(""); return }; if (rec != null) { closePanel(); say("zoom", t("Stop the recording first", "මුලින් recording එක නවත්වන්න", "முதலில் பதிவை நிறுத்தவும்")); return }; ask("zoom") }

    /** The person answered Android's question. */
    fun allowed(what: String, d: Intent?) {
        if (began == 0L) return
        if (d == null) { say(if (what == "zoom") "zoom" else "record", t("Not allowed, so nothing was started", "අවසර දුන්නේ නෑ, ඒ නිසා පටන් ගත්තේ නෑ", "அனுமதி இல்லை, எனவே தொடங்கவில்லை"), "", 2500); return }
        front(true)
        main.postDelayed({
            try {
                val mp = (getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager).getMediaProjection(Activity.RESULT_OK, d) ?: throw IllegalStateException("none")
                val s = size(); val dpi = resources.displayMetrics.densityDpi
                if (what == "zoom") openLens(mp, s, dpi) else {
                    val r = GameRecorder(this, mp, s.x, s.y, dpi, GameStore.int(this, "quality")) { f -> recorded(f) }
                    if (r.start()) { rec = r; say("record", t("Recording", "Record වෙනවා", "பதிவாகிறது"), t("Tap Z, then Stop.", "නවත්වන්න: Z, ඊට පස්සේ Stop.", "நிறுத்த: Z, பிறகு Stop."), 2500) } else { front(false); say("record", t("This phone cannot record now", "මේ phone එකට දැන් record කරන්න බෑ", "இப்போது பதிவு செய்ய முடியாது")) }
                }
            } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "allowed", e); front(false); say("record", t("It did not work. Try again.", "හරි ගියේ නෑ. ආයේ බලන්න.", "சரியாகவில்லை. மீண்டும் முயலவும்.")) }
        }, 500)
    }
    private fun recorded(f: java.io.File?) {
        rec = null; off(dot); dot = null; if (began != 0L) front(false)
        if (f == null) { if (began != 0L) say("record", t("The video could not be saved", "Video එක save වුණේ නෑ", "Video சேமிக்கப்படவில்லை")); return }
        val c = applicationContext
        Thread { val u = try { GameFiles.save(c, f.inputStream(), "Zonara-${System.currentTimeMillis()}.mp4", "video/mp4") } catch (e: Exception) { android.util.Log.w("ZonaraGame", "save", e); null }; f.delete()
            main.post { if (u != null) videos++; if (began != 0L) say("record", if (u != null) t("Saved in Movies/Zonara", "Movies/Zonara වල save වුණා", "Movies/Zonara-இல் சேமிக்கப்பட்டது") else t("The video could not be saved", "Video එක save වුණේ නෑ", "Video சேமிக்கப்படவில்லை"), "", 2500) } }.start()
    }

    private fun openLens(mp: android.media.projection.MediaProjection, s: Point, dpi: Int) {
        val d = minOf(dp(128), minOf(s.x, s.y) * 2 / 5)
        val l = GameLens(this, mp, s.x, s.y, dpi, GameStore.int(this, "zoom").coerceIn(2, 4).toFloat()) { main.post { closeLens() } }
        val box = FrameLayout(this).apply { outlineProvider = object : ViewOutlineProvider() { override fun getOutline(v: View, o: Outline) = o.setOval(0, 0, v.width, v.height) }; clipToOutline = true; addView(l, FrameLayout.LayoutParams(-1, -1)); addView(GameLensRing(context), FrameLayout.LayoutParams(-1, -1)) }
        lens = l; lensBox = box
        // beside the middle, so that it never shows itself
        on(box, d, d, if (s.x > s.y) s.x / 2 - d - dp(46) else (s.x - d) / 2, if (s.x > s.y) dp(34) else s.y / 2 - d - dp(70), false) { flags = flags or WindowManager.LayoutParams.FLAG_SECURE }
    }
    private fun closeLens() { val l = lens ?: return; lens = null; off(lensBox); lensBox = null; l.end(); if (began != 0L) front(rec != null) }

    // ---------------- macros ----------------
    private fun macros(v: LinearLayout) {
        for (m in GameStore.macros(this, game)) v.addView(LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL; background = GameLook.round(GameLook.CARD, dp(18).toFloat()); setPadding(dp(14), dp(8), dp(8), dp(8))
            val on = m.optBoolean("on", true)
            addView(GameLook.words(context, m.optString("name"), 14f, GameLook.TEXT, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(GameLook.words(context, if (on) "On" else "Off", 12f, if (on) GameLook.INK else GameLook.SUB, true).apply { background = if (on) GameLook.pearl(dp(14).toFloat()) else GameLook.round(0xFF3A3A3E.toInt(), dp(14).toFloat()); setPadding(dp(14), dp(8), dp(14), dp(8)); setOnClickListener { GameStore.put(context, m.put("on", !on)); draw(); openPanel("macro") } })
            addView(round("no") { GameStore.drop(context, m.optString("id")); draw(); openPanel("macro") }.apply { (layoutParams as LinearLayout.LayoutParams).leftMargin = dp(6) })
        }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
        chips(v, listOf("+ Macro" to true, "+ Combo" to false)) { if (it == 0) points() else tape() }
        hint(v, t("In the game: tap the small button to run it, hold it to move it.\nSome games do not allow macros.", "Game එකේදී: පොඩි button එක ඔබුවාම වැඩ කරනවා, ඔබාගෙන ඇද්දොත් තැන මාරු වෙනවා.\nසමහර games වල macros වලට ඉඩ නෑ.", "Game-இல்: சிறிய button-ஐ அழுத்தினால் இயங்கும், பிடித்து இழுத்தால் நகரும்.\nசில games macros-ஐ அனுமதிக்காது."))
    }

    private fun macroKey(m: JSONObject, s: Point) {
        val id = m.optString("id"); val d = dp(42)
        val k = GameBall(this, m.optString("name").let { n -> if (n.length <= 2) n else n.filter { it.isDigit() }.takeLast(2).let { x -> (if (m.optString("kind") == "combo") "C" else "M") + x } }, false, { dx, dy, over -> val v = keys[id]; val p = v?.let { places[it] }
            if (v != null && p != null) { val z = size(); p.x = (p.x + dx).coerceIn(0, z.x - d); p.y = (p.y + dy).coerceIn(0, z.y - d); upd(v); if (over) GameStore.macros(this).firstOrNull { it.optString("id") == id }?.let { GameStore.put(this, it.put("x", p.x / z.x.toDouble()).put("y", p.y / z.y.toDouble())) } } }, { fire(id) }, false)
        keys[id] = k
        on(k, d, d, (m.optDouble("x", .8) * s.x).toInt().coerceIn(0, s.x - d), (m.optDouble("y", .5) * s.y).toInt().coerceIn(0, s.y - d), true)
    }
    private var firing = ""
    private fun fire(id: String) {
        if (!GameAccess.ready) return GameAccess.connect(this) { if (it) fire(id) else needs() }
        val m = GameStore.macros(this).firstOrNull { it.optString("id") == id } ?: return
        val k = keys[id]
        if (firing == id) { firing = ""; k?.live = false; GameAccess.work.execute { GameAccess.stop() }; return }   // a second tap stops it
        keys[firing]?.live = false
        val s = size(); val e = m.optJSONArray("ev") ?: return; val again = m.optBoolean("again")
        val b = StringBuilder(); var end = 0
        for (i in 0 until e.length()) { val a = e.getJSONArray(i); end = a.getInt(0); b.append(end).append(',').append(a.getInt(1)).append(',').append(a.getInt(2)).append(',').append((a.getDouble(3) * s.x).toFloat()).append(',').append((a.getDouble(4) * s.y).toFloat()).append(';') }
        firing = id; k?.live = true
        GameAccess.work.execute {
            GameAccess.play(b.toString(), again); Thread.sleep(250)
            if (GameAccess.blocked()) main.post {
                if (firing == id) { firing = ""; k?.live = false }
                if (began != 0L) say("macro", t("This phone blocks it", "මේ phone එක ඉඩ දෙන්නේ නෑ", "இந்த phone தடுக்கிறது"), t("In Developer options turn on \"USB debugging (Security settings)\", then start Shizuku again.", "Developer options වල \"USB debugging (Security settings)\" on කරලා Shizuku ආයේ start කරන්න.", "Developer options-இல் \"USB debugging (Security settings)\"-ஐ on செய்து Shizuku-ஐ மீண்டும் தொடங்கவும்."), 9000)
            }
        }
        if (!again) main.postDelayed({ if (firing == id) { firing = ""; k?.live = false } }, end + 150L)
    }

    private fun bottomBar(text: TextView, l: List<Triple<String, Boolean, () -> Unit>>) = LinearLayout(this).apply {
        gravity = Gravity.CENTER_VERTICAL; background = GameLook.round(GameLook.BG, dp(24).toFloat()); setPadding(dp(16), dp(9), dp(9), dp(9))
        addView(text, LinearLayout.LayoutParams(-2, -2).apply { rightMargin = dp(10) })
        for ((n, main, f) in l) addView(GameLook.words(context, n, 13f, if (main) GameLook.INK else GameLook.TEXT, true).apply { background = if (main) GameLook.pearl(dp(16).toFloat()) else GameLook.round(GameLook.CARD, dp(16).toFloat()); setPadding(dp(14), dp(10), dp(14), dp(10)); setOnClickListener { f() } }, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(6) })
    }
    private fun full(v: View, bar: View) {
        closePanel(); ball?.visibility = View.GONE; for (k in keys.values) k.visibility = View.GONE
        val s = size()
        val f = FrameLayout(this).apply { addView(v, FrameLayout.LayoutParams(-1, -1)); addView(bar, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = dp(34) }) }
        cover = f; on(f, s.x, s.y, 0, 0, true)
    }
    private fun uncover() { off(cover); cover = null; hide(hidden); draw() }
    private fun fresh(kind: String, ev: JSONArray, again: Boolean) {
        val n = GameStore.macros(this, game).filter { it.optString("kind") == kind }.mapNotNull { it.optString("name").filter { c -> c.isDigit() }.toIntOrNull() }.maxOrNull() ?: 0
        GameStore.put(this, JSONObject().put("id", "m" + System.currentTimeMillis()).put("name", (if (kind == "combo") "Combo " else "Macro ") + (n + 1)).put("kind", kind).put("game", game).put("on", true).put("x", .8).put("y", .3 + .1 * (keys.size % 5)).put("again", again).put("ev", ev))
        uncover()
        say("ok", t("Saved. Its button is on the screen now.", "Save වුණා. ඒකේ button එක දැන් screen එකේ තියෙනවා.", "சேமிக்கப்பட்டது. அதன் button இப்போது திரையில் உள்ளது."), t("Tap it to run, hold to move.", "ඔබුවාම වැඩ කරනවා, ඔබාගෙන ඇද්දොත් තැන මාරු වෙනවා.", "அழுத்தினால் இயங்கும், பிடித்து இழுத்தால் நகரும்."), 6000)
    }

    /** A new macro: the places are tapped one after the other. */
    private fun points() {
        val words = GameLook.words(this, t("Tap the places in order", "තැන් පිළිවෙලට ඔබන්න", "இடங்களை வரிசையாக அழுத்தவும்"), 13.5f, GameLook.TEXT, true).apply { maxWidth = dp(190) }
        var again = false; lateinit var v: GamePoints; lateinit var b: LinearLayout
        v = GamePoints(this) { words.text = if (v.l.isEmpty()) t("Tap the places in order", "තැන් පිළිවෙලට ඔබන්න", "இடங்களை வரிசையாக அழுத்தவும்") else t("${v.l.size} places. Drag to move.", "තැන් ${v.l.size}. ඇදලා තැන හදන්න.", "${v.l.size} இடங்கள். இழுத்து நகர்த்தவும்.") }
        b = bottomBar(words, listOf(Triple(t("Repeat: off", "Repeat: off", "Repeat: off"), false) { again = !again; (b.getChildAt(1) as TextView).text = if (again) "Repeat: on" else "Repeat: off" }, Triple("↶", false) { if (v.l.isNotEmpty()) v.l.removeAt(v.l.size - 1); v.invalidate() }, Triple("✕", false) { uncover() }, Triple(t("Save", "Save", "Save"), true) {
            if (v.l.isNotEmpty()) { val s = size(); val ev = JSONArray(); var at = 0; for (p in v.l) { val x = p[0] / s.x.toDouble(); val y = p[1] / s.y.toDouble(); ev.put(JSONArray(listOf(at, 0, 0, x, y))); ev.put(JSONArray(listOf(at + 45, 1, 0, x, y))); at += 120 }; fresh("macro", ev, again) }
        }))
        full(v, b)
    }

    /** A new combo: the fingers are recorded, 20 seconds at most. */
    private fun tape() {
        val words = GameLook.words(this, t("Touch the screen like in the game", "Game එකේ වගේ screen එක ඔබන්න", "Game போல திரையைத் தொடவும்"), 13.5f, GameLook.TEXT, true).apply { maxWidth = dp(190) }
        lateinit var v: GameTape
        val clock = object : Runnable { override fun run() { if (cover == null || v.parent == null) return; words.text = "● %.1f s".format(v.ms / 1000f); if (v.ms < 20_000) main.postDelayed(this, 100) else store(v) } }
        v = GameTape(this) { main.post(clock) }
        full(v, bottomBar(words, listOf(Triple("↺", false) { uncover(); tape() }, Triple("✕", false) { uncover() }, Triple(t("Save", "Save", "Save"), true) { store(v) })))
    }
    private fun store(v: GameTape) {
        if (v.ev.isEmpty()) return
        val s = size(); val ev = JSONArray()
        for (a in v.ev) ev.put(JSONArray(listOf(a[0].toInt(), a[1].toInt(), a[2].toInt(), Math.round(a[3] / s.x * 10000) / 10000.0, Math.round(a[4] / s.y * 10000) / 10000.0)))
        fresh("combo", ev, false)
    }
}
