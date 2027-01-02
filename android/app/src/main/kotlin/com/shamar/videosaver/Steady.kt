package com.shamar.videosaver

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.telephony.TelephonyManager
import org.json.JSONArray
import org.json.JSONObject
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * SteadyNet: keeps the mobile internet awake. A phone network puts a phone to sleep after some seconds without data, and on a busy one it
 * takes long to come back, or nothing comes at all although the bars are full. A very small question every few seconds keeps that from
 * happening. When nothing answers any more, the line is checked again, and with Pro it is made new (Airplane mode on and off, see SteadyAssist).
 */
object Steady {
    const val TURBO = 2
    const val GAME = 1
    private var p: SharedPreferences? = null
    fun prefs(c: Context): SharedPreferences = p ?: c.applicationContext.getSharedPreferences("steady", Context.MODE_PRIVATE).also { p = it }

    @Volatile var running = false
    /** live | wifi | battery | screen | stuck | refresh | none (no network at all) */
    @Volatile var state = "off"
    @Volatile var ping = -1
    @Volatile var gap = 0
    /** A game of Game Mode is running: a question every second, also on Wi-Fi. Only in memory: when the app is gone it is over. */
    @Volatile var match = false
    @Volatile var seq = 0                          // how many answers there were
    @Volatile var stucks = 0
    private val pings = ArrayDeque<Int>()          // the last ones, -1 = no answer
    private val log = ArrayDeque<Pair<Long, String>>()

    @Synchronized fun add(ms: Int) { ping = ms; seq++; pings.addLast(ms); while (pings.size > 40) pings.removeFirst(); note(if (ms < 0) "-" else "$ms ms") }
    @Synchronized fun note(t: String) { log.addFirst(System.currentTimeMillis() to t); while (log.size > 80) log.removeLast() }
    @Synchronized fun clear() { pings.clear(); ping = -1 }

    fun on(c: Context) = prefs(c).getBoolean("on", false)
    /** Pro counts until the day the app was told it ends (0 = no end). */
    fun pro(c: Context): Boolean { val s = prefs(c); val u = s.getLong("proUntil", 0L); return s.getBoolean("pro", false) && (u == 0L || u > System.currentTimeMillis()) }
    fun game(c: Context) = pro(c) && prefs(c).getLong("game", 0L) > System.currentTimeMillis()

    /** Seconds between two questions; 0 = found by itself (Pro). */
    fun speed(c: Context): Int { val s = prefs(c).getInt("speed", 5).takeIf { it in listOf(0, TURBO, 5, 10, 15, 30) } ?: 5; return if (s == 0 && !pro(c)) 5 else s }

    // ---- the days, for the report ----
    private fun day(t: Long = System.currentTimeMillis()) = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(t))
    @Synchronized fun count(c: Context, what: String, n: Int = 1) {
        try {
            val s = prefs(c); val all = JSONObject(s.getString("days", "{}") ?: "{}")
            val d = all.optJSONObject(day()) ?: JSONObject().also { all.put(day(), it) }
            d.put(what, d.optInt(what) + n)
            val keep = all.keys().asSequence().toList().sorted().takeLast(7)
            val out = JSONObject(); keep.forEach { out.put(it, all.get(it)) }
            s.edit().putString("days", out.toString()).apply()
        } catch (_: Exception) {}
    }

    // ---- how fast it goes right now, bytes a second ----
    private val was = ArrayDeque<LongArray>()   // the last looks: time, came in, went out
    private var rate = 0L to 0L
    /** What went through the phone's own line. The numbers of all lines together would count everything twice with a VPN. */
    fun bytes(c: Context): Pair<Long, Long> {
        val cm = c.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        @Suppress("DEPRECATION") val real = try { cm.allNetworks.mapNotNull { n -> cm.getNetworkCapabilities(n)?.let { n to it } }.filter { !it.second.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && it.second.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) } } catch (_: Exception) { emptyList() }
        val w = real.firstOrNull { !it.second.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) }
        if (w == null) return TrafficStats.getMobileRxBytes() to TrafficStats.getMobileTxBytes()
        if (Build.VERSION.SDK_INT >= 31) cm.getLinkProperties(w.first)?.interfaceName?.let { val r = TrafficStats.getRxBytes(it); val t = TrafficStats.getTxBytes(it); if (r >= 0 && t >= 0) return r to t }
        return TrafficStats.getTotalRxBytes() to TrafficStats.getTotalTxBytes()
    }
    /** Android renews its numbers only about once a second: two looks right behind each other jump between nothing and double. So the last three seconds count. */
    private fun flow(c: Context): Pair<Long, Long> {
        val t = SystemClock.elapsedRealtime(); val l = was.lastOrNull()
        if (l != null && t - l[0] < 400) return rate
        val (r, s) = bytes(c)
        if (l != null && (t - l[0] > 5000 || r < l[1] || s < l[2] || (r - l[1]) / maxOf(1, t - l[0]) > 300_000)) was.clear()   // a long break, or another line
        was.addLast(longArrayOf(t, r, s))
        while (was.size > 2 && t - was.first()[0] > 3300) was.removeFirst()
        val f = was.first(); val gone = t - f[0]
        rate = if (gone < 700) 0L to 0L else (r - f[1]) * 1000 / gone to (s - f[2]) * 1000 / gone
        return rate
    }

    @Synchronized fun view(c: Context): Map<String, Any?> {
        val (down, up) = flow(c)
        val s = prefs(c)
        val days = try { JSONObject(s.getString("days", "{}") ?: "{}") } catch (_: Exception) { JSONObject() }
        return mapOf(
            "on" to on(c), "running" to running, "state" to (if (running) state else "off"), "ping" to ping, "gap" to gap, "speed" to speed(c), "pings" to pings.toList(),
            "log" to log.map { mapOf("at" to it.first, "t" to it.second) }, "auto" to s.getBoolean("auto", false), "down" to down, "up" to up,
            "address" to (s.getString("address", "") ?: ""), "game" to game(c), "touch" to SteadyAssist.allowed(c), "tile" to s.getBoolean("tile", false), "pro" to pro(c),
            "airplane" to SteadyAssist.airplane(c),
            "days" to days.keys().asSequence().toList().sorted().map { k -> val d = days.getJSONObject(k); mapOf("d" to k, "stuck" to d.optInt("stuck"), "self" to d.optInt("self"), "fixed" to d.optInt("fixed"), "sum" to d.optInt("sum"), "n" to d.optInt("n")) }
        )
    }

    fun start(c: Context): Boolean = try {
        prefs(c).edit().putBoolean("on", true).apply()
        val i = Intent(c, SteadyService::class.java)
        if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        true
    } catch (e: Exception) { false }

    fun matchOn(c: Context) {
        if (match && running) return
        match = true
        if (running) { SteadyService.me?.again(0); return }
        try { val i = Intent(c, SteadyService::class.java); if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i) } catch (e: Exception) { match = false; android.util.Log.w("SteadyNet", "match", e) }
    }
    /** The game is over: as it was before. */
    fun matchOff(c: Context) {
        if (!match) return
        match = false
        if (on(c)) SteadyService.me?.again(0) else { c.stopService(Intent(c, SteadyService::class.java)); tile(c) }
    }

    fun stop(c: Context) {
        match = false
        prefs(c).edit().putBoolean("on", false).putLong("game", 0L).apply()
        c.stopService(Intent(c, SteadyService::class.java))
        tile(c)
    }

    fun tile(c: Context) { if (Build.VERSION.SDK_INT >= 24) try { TileService.requestListeningState(c, ComponentName(c, SteadyTile::class.java)) } catch (_: Exception) {} }

    /** "example.com", "1.2.3.4:5000" or a whole link. Null = not an address. */
    fun target(t: String): Pair<String, Int>? {
        val x = t.trim().removePrefix("https://").removePrefix("http://").substringBefore('/').trim()
        val m = Regex("^([A-Za-z0-9.-]{3,120})(?::(\\d{1,5}))?$").find(x) ?: return null
        val port = m.groupValues[2].ifEmpty { "443" }.toInt()
        return if (port in 1..65535 && m.groupValues[1].contains('.')) m.groupValues[1] to port else null
    }
}

class SteadyService : Service() {
    companion object {
        const val CHANNEL = "steady"
        const val ID = 777005
        const val REFRESH = "com.shamar.videosaver.STEADY_REFRESH"
        const val STOP = "com.shamar.videosaver.STEADY_STOP"
        @Volatile var me: SteadyService? = null
    }

    private lateinit var thread: HandlerThread
    private lateinit var work: Handler
    private val main = Handler(Looper.getMainLooper())
    private lateinit var cm: ConnectivityManager
    private lateinit var power: PowerManager
    private var wake: PowerManager.WakeLock? = null
    @Volatile private var net: Network? = null
    @Volatile private var mobile = false
    @Volatile private var wifi = false
    @Volatile private var vpn = false
    private var came = 0L                     // bytes that had come in at the last look
    private var turned = 0
    private var bad = 0                       // questions in a row without an answer
    private var stuckAt = 0L
    private var nextFix = 0L                  // a refresh that did not help is not tried again at once
    private var waitFix = 180_000L
    private var shown = ""

    override fun onBind(i: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        me = this
        cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        power = getSystemService(Context.POWER_SERVICE) as PowerManager
        thread = HandlerThread("steady").also { it.start() }
        work = Handler(thread.looper)
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL) == null) nm.createNotificationChannel(NotificationChannel(CHANNEL, "SteadyNet", NotificationManager.IMPORTANCE_LOW).apply { setSound(null, null); setShowBadge(false) })
        }
        val f = IntentFilter().apply { addAction(Intent.ACTION_SCREEN_ON); addAction(Intent.ACTION_SCREEN_OFF); addAction(Intent.ACTION_USER_PRESENT); addAction(Intent.ACTION_POWER_CONNECTED) }
        registerReceiver(ears, f)
        try { cm.registerDefaultNetworkCallback(lines) } catch (_: Exception) {}
    }

    override fun onStartCommand(i: Intent?, flags: Int, id: Int): Int {
        try {
            val n = notice("")
            if (Build.VERSION.SDK_INT >= 34) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE) else startForeground(ID, n)
        } catch (e: Exception) {
            android.util.Log.w("SteadyNet", "start", e)
            stopSelf(); return START_NOT_STICKY
        }
        when (i?.action) {
            STOP -> { Steady.stop(this); return START_NOT_STICKY }
            REFRESH -> { if (Steady.pro(this)) refresh(true) else open(); }
        }
        if (!Steady.on(this) && !Steady.match) { stopSelf(); return START_NOT_STICKY }
        if (!Steady.running) { Steady.running = true; Steady.state = "live"; Steady.clear() }
        Steady.tile(this)
        again(0)
        return START_STICKY
    }

    override fun onDestroy() {
        Steady.running = false; Steady.state = "off"; me = null
        work.removeCallbacksAndMessages(null); thread.quitSafely()
        try { unregisterReceiver(ears) } catch (_: Exception) {}
        try { cm.unregisterNetworkCallback(lines) } catch (_: Exception) {}
        hold(false)
        try { line?.close() } catch (_: Exception) {}
        Steady.tile(this)
        super.onDestroy()
    }

    private val ears = object : BroadcastReceiver() { override fun onReceive(c: Context, i: Intent) { again(200) } }
    private val lines = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(n: Network) { net = n; again(300) }
        override fun onLost(n: Network) { if (net == n) { net = null; vpn = false; mobile = false; wifi = false; again(1500) } }
        override fun onCapabilitiesChanged(n: Network, x: NetworkCapabilities) {
            val was = mobile to wifi
            net = n
            vpn = x.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            wifi = x.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || x.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
            mobile = x.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) && !wifi
            if (vpn && !wifi && !mobile) under()
            if (was != mobile to wifi) again(200)
        }
    }

    /** Many VPN apps do not say what they run on: then the lines under the tunnel are asked. */
    @Suppress("DEPRECATION")
    private fun under() {
        val l = try { cm.allNetworks.mapNotNull { cm.getNetworkCapabilities(it) } } catch (_: Exception) { emptyList() }
            .filter { !it.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) }
        wifi = l.any { it.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || it.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) }
        mobile = !wifi && (l.isEmpty() || l.any { it.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) })
    }

    private val turn = Runnable { val ms = try { step() } catch (e: Exception) { android.util.Log.w("SteadyNet", "step", e); 10_000L }; if (Steady.running) again(ms) }
    fun again(ms: Long) { work.removeCallbacks(turn); work.postDelayed(turn, ms) }

    private fun low(): Boolean {
        val b = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return false
        val n = b.getIntExtra(BatteryManager.EXTRA_LEVEL, 100) * 100 / maxOf(1, b.getIntExtra(BatteryManager.EXTRA_SCALE, 100))
        return b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) == 0 && n < (if (Steady.state == "battery") 25 else 20)
    }

    @android.annotation.SuppressLint("WakelockTimeout")
    private fun hold(on: Boolean) {
        if (on && wake == null) wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "zonara:steady").apply { setReferenceCounted(false); acquire() }
        if (!on) { try { wake?.release() } catch (_: Exception) {}; wake = null }
    }

    /** One question, and how long until the next one. */
    private fun step(): Long {
        val lit = power.isInteractive
        val game = Steady.match || Steady.game(this)
        if (Steady.state == "refresh") return 1000
        if (!Steady.match && low()) return rest("battery", 60_000)
        // in its deep sleep Android lets nothing through (only when the battery question was not allowed): that is not a stuck line
        if (!lit && Build.VERSION.SDK_INT >= 23 && power.isDeviceIdleMode && !power.isIgnoringBatteryOptimizations(packageName)) { bad = 0; return rest("screen", 60_000) }
        if (wifi && !game) { bad = 0; return rest("wifi", 60_000) }
        hold(!lit)
        if (vpn && net != null) under()               // Wi-Fi can change to mobile data under the tunnel
        if (net == null || !(mobile || wifi)) { say("none"); if (stuckAt == 0L) stuckAt = SystemClock.elapsedRealtime(); return if (fix()) 1000 else 5000 }

        // something is being loaded right now: the line is alive, and the question would only stand in its way
        val now = try { Steady.bytes(this).first } catch (_: Exception) { 0L }
        val more = now - came; came = now
        if (!game && more in 6_000L..200_000_000L && turned < 6) {
            turned++
            if (bad >= 3) { Steady.count(this, "self"); Steady.note("ok") }
            bad = 0; stuckAt = 0L; say("live")
            return Steady.speed(this).let { if (it == 0) 5 else it } * 1000L
        }
        turned = 0
        val a = ask()
        if (Steady.state == "refresh") return 1000
        came = try { Steady.bytes(this).first } catch (_: Exception) { came }
        // no answer to the question, but other things did arrive meanwhile: busy, not stuck
        if (a < 0 && came - now in 3_000L..200_000_000L) { bad = 0; stuckAt = 0L; say("live"); return 3000 }
        Steady.add(a)
        if (a >= 0) {
            Steady.count(this, "sum", a); Steady.count(this, "n")
            if (bad >= 3) { Steady.count(this, "self"); Steady.note("ok"); waitFix = 180_000L }
            bad = 0; stuckAt = 0L
            say("live")
            val s = if (game) Steady.GAME else Steady.speed(this).let { if (it == 0) smart(a) else it }
            Steady.gap = s
            return s * 1000L
        }
        bad++
        if (bad < 3) return 1200
        // nothing answers for about ten seconds: Android is asked to look at this line again, and then it is made new
        if (bad == 3) {
            stuckAt = SystemClock.elapsedRealtime()
            Steady.count(this, "stuck"); Steady.note("stuck"); Steady.stucks++
            say("stuck")
            try { net?.let { cm.reportNetworkConnectivity(it, false) } } catch (_: Exception) {}
            return 3000
        }
        say("stuck")
        // in a tunnel it is often only its server that does not answer: longer patience
        return if (bad >= (if (vpn) 9 else 5) && fix()) 1000 else 3000
    }

    private fun rest(why: String, ms: Long): Long { hold(false); say(why); Steady.gap = 0; return ms }

    // ---- found by itself: how long may it be quiet on this network? ----
    // When the radio slept, the first answer is much slower than one asked right behind it. Slept: ask more often. Awake: a little less often.
    private var calm = 0
    private fun op() = try { (getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager).networkOperator ?: "" } catch (_: Exception) { "" }
    private fun smart(first: Int): Int {
        if (vpn) return 6                        // through a tunnel the times say nothing about the radio
        val key = "smart" + op(); val s = Steady.prefs(this)
        var g = s.getFloat(key, 8f)
        val second = ask()
        if (second >= 0) {
            if (first > second * 1.7 + 60) { g = maxOf(3f, g * .8f); calm = 0 }
            else if (++calm >= 3) { g = minOf(25f, g * 1.12f); calm = 0 }
            s.edit().putFloat(key, g).apply()
        }
        return Math.round(g).coerceIn(3, 25)
    }

    // ---- the question: about a hundred bytes, there and back ----
    private var line: DatagramSocket? = null
    private var turnNo = 0
    private val asks = listOf("1.1.1.1", "8.8.8.8")

    /** Inside a tunnel the phone itself answers the short questions, also when nothing goes through: only a real answer from outside counts. */
    private fun web(): Int {
        val a = head()
        // a new line in the tunnel says hello three times first: the second question tells the real time
        return if (a > 250) head().let { if (it in 1 until a) it else a } else a
    }
    private fun head(): Int = try {
        val c = java.net.URL("https://connectivitycheck.gstatic.com/generate_204").openConnection() as java.net.HttpURLConnection
        c.connectTimeout = 5000; c.readTimeout = 5000; c.requestMethod = "HEAD"; c.useCaches = false; c.instanceFollowRedirects = false
        val t = SystemClock.elapsedRealtime()
        if (c.responseCode in 200..399) (SystemClock.elapsedRealtime() - t).toInt().coerceAtLeast(1) else -1   // the line stays open for the next one
    } catch (_: Exception) { -1 }

    private fun ask(): Int {
        if (vpn) return web()
        val own = Steady.target(Steady.prefs(this).getString("address", "") ?: "")
        if (own != null) { val t = tcp(own.first, own.second); if (t >= 0 || bad == 0) return t }   // the own address may be down: that is not a dead line
        val a = udp(asks[turnNo % asks.size])
        if (a >= 0) return a
        turnNo++
        return tcp("connectivitycheck.gstatic.com", 443)   // some networks do not let the short way through
    }

    private fun udp(host: String): Int = try {
        val id = (System.nanoTime() and 0xffff).toInt()
        val q = byteArrayOf((id shr 8).toByte(), id.toByte(), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 6, 'g'.code.toByte(), 'o'.code.toByte(), 'o'.code.toByte(), 'g'.code.toByte(), 'l'.code.toByte(), 'e'.code.toByte(), 3, 'c'.code.toByte(), 'o'.code.toByte(), 'm'.code.toByte(), 0, 0, 1, 0, 1)
        val s = line?.takeIf { !it.isClosed } ?: DatagramSocket().also { line = it }
        s.soTimeout = 2500
        val t = SystemClock.elapsedRealtime()
        s.send(DatagramPacket(q, q.size, InetAddress.getByName(host), 53))
        val b = ByteArray(600); var ms = -1
        while (ms < 0) {
            val left = 2500 - (SystemClock.elapsedRealtime() - t)
            if (left <= 0) break
            s.soTimeout = left.toInt().coerceAtLeast(1)
            val r = DatagramPacket(b, b.size); s.receive(r)
            if (r.length >= 12 && b[0] == q[0] && b[1] == q[1]) ms = (SystemClock.elapsedRealtime() - t).toInt().coerceAtLeast(1)   // not a late one
        }
        ms
    } catch (_: Exception) { try { line?.close() } catch (_: Exception) {}; line = null; -1 }

    private fun tcp(host: String, port: Int): Int = try {
        val a = InetAddress.getByName(host)
        Socket().use { s -> val t = SystemClock.elapsedRealtime(); s.connect(InetSocketAddress(a, port), 3000); (SystemClock.elapsedRealtime() - t).toInt().coerceAtLeast(1) }
    } catch (_: Exception) { -1 }

    // ---- a new line ----
    /** By itself, when that was switched on: only with the phone in use, never during a call. True = it began. */
    private fun fix(): Boolean {
        val s = Steady.prefs(this)
        if (Steady.match) return false   // never by itself in the middle of a game: the line is gone for some seconds
        if (!Steady.pro(this) || !s.getBoolean("auto", false) || SystemClock.elapsedRealtime() < nextFix) return false
        if (stuckAt == 0L || SystemClock.elapsedRealtime() - stuckAt < 8000) return false
        return refresh(false)
    }

    fun refresh(asked: Boolean): Boolean {
        val t = SteadyAssist.me
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val locked = (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked
        if (t == null || Steady.state == "refresh" || !power.isInteractive || locked || am.mode != AudioManager.MODE_NORMAL || SteadyAssist.airplane(this)) return false
        val before = Steady.state
        say("refresh")
        val began = SystemClock.elapsedRealtime()
        main.post {
            t.refresh { ok ->
                work.post {
                    if (!ok) { nextFix = SystemClock.elapsedRealtime() + 600_000L; say(before); Steady.note("refresh failed"); again(0); return@post }
                    // the phone looks for its network: up to half a minute
                    var ms = -1
                    while (ms < 0 && SystemClock.elapsedRealtime() - began < 45_000) { Thread.sleep(1000); if (net != null && (mobile || wifi)) ms = ask() }
                    waitFix = if (ms >= 0) 180_000L else minOf(waitFix * 2, 1_800_000L)
                    nextFix = SystemClock.elapsedRealtime() + (if (ms >= 0) 60_000L else waitFix)
                    if (ms >= 0) { Steady.count(this, "fixed"); Steady.add(ms); Steady.note("refreshed") ; bad = 0; stuckAt = 0L } else Steady.note("refresh failed")
                    say(if (ms >= 0) "live" else "stuck")
                    again(500)
                }
            }
        }
        return true
    }

    // ---- the notification ----
    private fun words(): String = when (Steady.state) {
        "live" -> if (Steady.ping >= 0) "Net is on, ${Steady.ping} ms" else "Net is on"
        "wifi" -> "On Wi-Fi: resting"
        "battery" -> "Battery is low: resting"
        "screen" -> "Screen is off: resting"
        "stuck" -> "The net is stuck"
        "refresh" -> "Refreshing the net"
        "none" -> "No signal"
        else -> "On"
    }
    private var shownAt = 0L
    private fun say(s: String) {
        Steady.state = s
        val t = words()
        // the number alone does not need a new notification every two seconds
        if (t == shown || (s == "live" && shown.startsWith("Net is on") && SystemClock.elapsedRealtime() - shownAt < 15_000)) return
        shown = t; shownAt = SystemClock.elapsedRealtime()
        try { (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(ID, notice(t)) } catch (_: Exception) {}
    }

    private fun open() { try { startActivity(page().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) {} }
    private fun page() = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra("route", "steady")

    @Suppress("DEPRECATION")
    private fun notice(text: String): Notification {
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        fun act(name: String, a: String, n: Int) = b.addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?, name,
            PendingIntent.getService(this, n, Intent(this, SteadyService::class.java).setAction(a), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)).build())
        b.setSmallIcon(R.drawable.ic_stat_msbot).setColor(0xFF9C7E55.toInt()).setContentTitle("SteadyNet").setContentText(text.ifEmpty { "On" }).setOngoing(true).setShowWhen(false).setOnlyAlertOnce(true)
            .setContentIntent(PendingIntent.getActivity(this, 72, page(), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        if (Steady.pro(this) && SteadyAssist.me != null) act("Refresh", REFRESH, 73)
        act("Turn off", STOP, 74)
        return b.build()
    }
}

/** The button in the panel that is pulled down from the top. */
class SteadyTile : TileService() {
    private fun draw() { qsTile?.apply { state = if (Steady.on(this@SteadyTile)) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE; label = "SteadyNet"; updateTile() } }
    override fun onTileAdded() { Steady.prefs(this).edit().putBoolean("tile", true).apply() }
    override fun onTileRemoved() { Steady.prefs(this).edit().putBoolean("tile", false).apply() }
    override fun onStartListening() = draw()
    override fun onClick() {
        if (Steady.on(this)) Steady.stop(this) else Steady.start(this)
        draw()
    }
}

/** The phone was started again: it goes on when it was on. */
class SteadyBoot : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) { if (i.action == Intent.ACTION_BOOT_COMPLETED && Steady.on(c)) Steady.start(c) }
}
