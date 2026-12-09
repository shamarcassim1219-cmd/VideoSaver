package com.shamar.videosaver

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.util.Base64
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import kotlin.concurrent.thread

/**
 * License check. The server signs every answer (ECDSA P-256); the app only trusts
 * answers that verify against PUBLIC_KEY, so a fake server cannot unlock the app.
 */
object License {
    /** Your Cloudflare Worker address (no trailing slash), e.g. https://vidro-license.yourname.workers.dev */
    val SERVER: String get() = Secrets.server

    private val PUBLIC_KEY: String get() = Secrets.publicKey

    private const val PREFS = "license"
    private const val RECHECK_MS = 2L * 60_000       // ask the server every 2 minutes while the app is open
    private const val OFFLINE_GRACE_MS = 3L * 24 * 3600_000 // must go online at least every 3 days

    private val KEY_RE = Regex("VID(?:-[A-Z0-9]{4}){4}")
    private val REC_RE = Regex("REC-[A-Z0-9]{4}-[A-Z0-9]{4}")

    /** Answers from the server that definitely mean "this key is no good": the app locks and says why. */
    private val FINAL_CODES = setOf("invalid", "revoked", "expired", "devices", "reset")

    enum class Status { OK, NONE, EXPIRED, STALE }
    sealed class Result {
        object Ok : Result()
        class Rejected(val message: String, val code: String = "", val req: String = "") : Result()
        class NetworkError(val host: String, val online: Boolean, val why: String) : Result()
    }

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun deviceId(c: Context): String {
        val id = Settings.Secure.getString(c.contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown"
        val h = MessageDigest.getInstance("SHA-256").digest((id + c.packageName).toByteArray())
        return h.joinToString("") { "%02x".format(it) }.substring(0, 32)
    }

    fun savedKey(c: Context): String = prefs(c).getString("key", "") ?: ""

    /**
     * Log out: removes the key and the signed answer from this phone (written to disk right away).
     * Returns true ONLY when it really worked, i.e. no key is saved and the app is locked again.
     */
    fun logout(c: Context): Boolean = try {
        val ok = prefs(c).edit()
            .remove("key").remove("payload").remove("sig").remove("lastOk")
            .remove("lastCode").remove("lastMsg").remove("lastReq").remove("fails")
            .commit()
        ok && savedKey(c).isEmpty() && status(c) == Status.NONE
    } catch (e: Exception) { false }

    /** Failed tries in a row on the lock screen (counted only). */
    fun addFail(c: Context): Int {
        val p = prefs(c)
        val n = p.getInt("fails", 0) + 1
        p.edit().putInt("fails", n).apply()
        return n
    }
    fun clearFails(c: Context) { prefs(c).edit().remove("fails").apply() }

    /** Why the app was locked last time: (server code, message), or null. */
    fun lastReason(c: Context): Pair<String, String>? {
        val p = prefs(c)
        val code = p.getString("lastCode", null) ?: return null
        return Pair(code, p.getString("lastMsg", "") ?: "")
    }

    /** 8-digit request code the server gave after "key already in use", or "". */
    fun lastRequest(c: Context): String = prefs(c).getString("lastReq", "") ?: ""

    /** Pull a key or recovery code out of whatever the user pasted (a whole WhatsApp message is fine). */
    fun extractKey(text: String): String? = KEY_RE.find(text.uppercase())?.value
    fun extractRecovery(text: String): String? = REC_RE.find(text.uppercase())?.value

    /** Time that cannot be wound back by changing the phone clock. */
    private fun now(c: Context): Long {
        val p = prefs(c)
        val t = maxOf(System.currentTimeMillis(), p.getLong("maxSeen", 0))
        p.edit().putLong("maxSeen", t).apply()
        return t
    }

    fun status(c: Context): Status {
        val p = prefs(c)
        val payload = p.getString("payload", null) ?: return Status.NONE
        val sig = p.getString("sig", null) ?: return Status.NONE
        if (!verify(payload, sig)) return Status.NONE
        val j = try { JSONObject(payload) } catch (e: Exception) { return Status.NONE }
        if (j.optString("d") != deviceId(c)) return Status.NONE
        val t = now(c)
        val exp = j.optLong("exp", 0)
        if (exp > 0 && t > exp) return Status.EXPIRED
        if (t - p.getLong("lastOk", 0) > OFFLINE_GRACE_MS) return Status.STALE
        return Status.OK
    }

    /** Expiry time (ms) of the saved key: 0 = lifetime, -1 = no key saved. Does not write anything. */
    fun expiryMs(c: Context): Long {
        val payload = prefs(c).getString("payload", null) ?: return -1L
        return try { JSONObject(payload).optLong("exp", 0) } catch (e: Exception) { -1L }
    }

    /** For the live Settings countdown: "Lifetime", "2d 04:12:33", "00:05:09", "Expired", "No active key". */
    fun timeLeftLive(c: Context): String {
        val exp = expiryMs(c)
        if (exp < 0) return "No active key"
        if (exp == 0L) return "Lifetime"
        val p = prefs(c)
        val t = maxOf(System.currentTimeMillis(), p.getLong("maxSeen", 0))
        val s = (exp - t) / 1000
        if (s <= 0) return "Expired"
        val d = s / 86400
        val h = (s % 86400) / 3600
        val m = (s % 3600) / 60
        val ss = s % 60
        val hms = String.format(java.util.Locale.US, "%02d:%02d:%02d", h, m, ss)
        return if (d >= 1) "${d}d $hms" else hms
    }

    /** "1 Dec 2026, 14:30" or "" when there is no end date. */
    fun expiryDateText(c: Context): String {
        val exp = expiryMs(c)
        if (exp <= 0) return ""
        return java.text.SimpleDateFormat("d MMM yyyy, HH:mm", java.util.Locale.US).format(java.util.Date(exp))
    }

    /** "Lifetime", "3 days 4h left", "5h 20m left", "12m left". */
    fun timeLeftText(c: Context): String {
        val payload = prefs(c).getString("payload", null) ?: return ""
        val exp = try { JSONObject(payload).optLong("exp", 0) } catch (e: Exception) { 0L }
        if (exp <= 0) return "Lifetime"
        val m = maxOf(0L, (exp - now(c)) / 60_000)
        val d = m / 1440
        val h = (m % 1440) / 60
        val mm = m % 60
        return when {
            d >= 1 -> "$d day${if (d == 1L) "" else "s"} ${h}h left"
            h >= 1 -> "${h}h ${mm}m left"
            else -> "${maxOf(1L, mm)}m left"
        }
    }

    /**
     * Call from a background thread. key = null re-checks the saved key.
     * key may also be a recovery code (REC-XXXX-XXXX) that the admin gave you after a phone reset.
     */
    private fun appVersion(c: Context): Int = try {
        val pi = c.packageManager.getPackageInfo(c.packageName, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) pi.longVersionCode.toInt() else @Suppress("DEPRECATION") pi.versionCode
    } catch (e: Exception) { 0 }

    /** One try, and when the connection dropped while the phone is online (weak signal, slow mobile data) one more try. */
    fun activate(c: Context, key: String?, recheck: Boolean = key == null): Result {
        val first = activateOnce(c, key, recheck)
        if (first is Result.NetworkError && first.online) {
            try { Thread.sleep(1500) } catch (e: InterruptedException) { }
            return activateOnce(c, key, recheck)
        }
        return first
    }

    private fun activateOnce(c: Context, key: String?, recheck: Boolean = key == null): Result {
        if (SERVER.contains("YOUR-APP")) {
            return Result.Rejected("License server address is not set. Put your Worker URL in License.SERVER (License.kt) and rebuild the app.", "config")
        }
        val raw = (key ?: savedKey(c)).trim().uppercase()
        if (raw.isEmpty()) return Result.Rejected("Paste your license key", "empty")
        val rec = REC_RE.find(raw)?.value
        val k = if (rec != null) "" else (KEY_RE.find(raw)?.value ?: raw)
        val dev = deviceId(c)
        return try {
            val conn = URL("$SERVER/api/activate").openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.connectTimeout = 15_000
            conn.readTimeout = 15_000
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            val deviceName = listOf(Build.MANUFACTURER, Build.MODEL)
                .map { it.trim() }.filter { it.isNotEmpty() }.distinct().joinToString(" ")
                .take(80).ifBlank { "Android device" }
            val body = JSONObject().put("device", dev).put("device_name", deviceName)
                .put("v", appVersion(c)).put("a", Tamper.sigHash(c))
            if (rec != null) body.put("recovery", rec) else body.put("key", k)
            val nonce = java.util.UUID.randomUUID().toString().replace("-", "")
            body.put("nonce", nonce)
            if (recheck) body.put("recheck", true)
            conn.outputStream.use { it.write(body.toString().toByteArray()) }
            val http = conn.responseCode
            val text = (if (http in 200..299) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() } ?: ""
            val r = try { JSONObject(text) } catch (e: Exception) {
                return Result.Rejected("Server error (HTTP $http). Check the Worker address and that it is deployed.", "server")
            }
            if (r.optBoolean("ok")) {
                val payload = r.getString("payload")
                val sig = r.getString("sig")
                val j = JSONObject(payload)
                val serverKey = j.optString("k")
                if (!verify(payload, sig)) {
                    return Result.Rejected("Could not verify the server answer. The PUBLIC_KEY in the app must match the SIGNING_KEY secret of your Worker.", "sig")
                }
                if (j.optString("n") != nonce) {
                    return Result.Rejected("Invalid server response (old answer). Try again.", "sig")
                }
                if (j.optString("d") != dev || (rec == null && serverKey != k)) {
                    return Result.Rejected("Invalid server response", "sig")
                }
                val t = maxOf(now(c), j.optLong("t", 0))
                prefs(c).edit()
                    .putString("key", serverKey).putString("payload", payload).putString("sig", sig)
                    .remove("lastCode").remove("lastMsg").remove("lastReq")
                    .putLong("lastOk", t).putLong("maxSeen", t).apply()
                Result.Ok
            } else {
                val code = r.optString("code")
                val msg = r.optString("error", "Rejected")
                val e = prefs(c).edit()
                if (code in FINAL_CODES) {
                    // the key itself is dead: lock the app and remember why, so the lock screen can say it
                    e.putString("lastCode", code).putString("lastMsg", msg)
                    val req = r.optString("req")
                    if (code == "devices" && req.isNotEmpty()) e.putString("lastReq", req) else e.remove("lastReq")
                    if (rec == null) {
                        e.putString("key", k).remove("payload").remove("sig").remove("lastOk")
                    }
                }
                e.apply()
                Result.Rejected(msg, code, r.optString("req"))
            }
        } catch (e: IOException) {
            Result.NetworkError(URL(SERVER).host, isOnline(c), e.javaClass.simpleName)
        } catch (e: Exception) {
            Result.Rejected("Unexpected error: ${e.message}", "server")
        }
    }

    private fun isOnline(c: Context): Boolean = try {
        val cm = c.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork)
        caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    } catch (e: Exception) { true }

    /** Quietly re-check with the server now and then; locks the app if the key was expired. */
    fun refreshIfDue(a: Activity, minAgeMs: Long = RECHECK_MS) {
        val c = a.applicationContext
        if (System.currentTimeMillis() - prefs(c).getLong("lastOk", 0) < minAgeMs) return
        thread {
            if (activate(c, null) is Result.Rejected) {
                a.runOnUiThread { if (!a.isFinishing) a.requireLicense(net = false) }
            }
        }
    }

    private val ui = android.os.Handler(android.os.Looper.getMainLooper())
    private var watcher: Runnable? = null

    /** While an activity is on screen: every 30 s lock if the key ran out, and re-check with the server when due. */
    fun watch(a: Activity) {
        unwatch()
        val r = object : Runnable {
            override fun run() {
                if (a.isFinishing || a.isDestroyed) return
                if (!a.requireLicense(net = false)) return
                refreshIfDue(a)
                ui.postDelayed(this, 30_000)
            }
        }
        watcher = r
        ui.postDelayed(r, 30_000)
    }

    fun unwatch() {
        watcher?.let { ui.removeCallbacks(it) }
        watcher = null
    }

    private fun verify(payload: String, sigB64: String): Boolean = try {
        val pk = KeyFactory.getInstance("EC")
            .generatePublic(X509EncodedKeySpec(Base64.decode(PUBLIC_KEY, Base64.DEFAULT)))
        val s = Signature.getInstance("SHA256withECDSA")
        s.initVerify(pk)
        s.update(payload.toByteArray())
        s.verify(rawToDer(Base64.decode(sigB64, Base64.DEFAULT)))
    } catch (e: Exception) { false }

    // WebCrypto gives r||s (64 bytes); Java wants DER.
    private fun rawToDer(raw: ByteArray): ByteArray {
        val half = raw.size / 2
        fun enc(b: ByteArray): ByteArray {
            var i = 0
            while (i < b.size - 1 && b[i] == 0.toByte()) i++
            var v = b.copyOfRange(i, b.size)
            if (v[0] < 0) v = byteArrayOf(0) + v
            return byteArrayOf(0x02, v.size.toByte()) + v
        }
        val r = enc(raw.copyOfRange(0, half))
        val s = enc(raw.copyOfRange(half, raw.size))
        return byteArrayOf(0x30, (r.size + s.size).toByte()) + r + s
    }
}

/** Put at the top of onCreate / onResume. Returns false (and opens the lock screen) when not licensed.
 *  [net] = also needs internet: without it the app does not open (the offline screen is shown). */
fun Activity.requireLicense(net: Boolean = true): Boolean {
    // a modified / re-signed copy of Vidro stops here (the device is never touched)
    if (Integrity.isEmulator()) {
        android.widget.Toast.makeText(this, "Vidro does not run on emulators.", android.widget.Toast.LENGTH_LONG).show()
        finishAffinity()
        return false
    }
    if (!Tamper.ok(this)) {
        android.widget.Toast.makeText(this, "This copy of Vidro has been modified and cannot run. Install the official app.", android.widget.Toast.LENGTH_LONG).show()
        finishAffinity()
        return false
    }
    if (net && !Err.online(this)) {
        startActivity(
            Intent(this, OfflineActivity::class.java)
                .putExtra("next", Intent(intent))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        )
        finish()
        return false
    }
    if (License.status(this) == License.Status.OK) return true
    startActivity(
        Intent(this, LicenseActivity::class.java)
            .putExtra("next", Intent(intent))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
    )
    finish()
    return false
}

class LicenseActivity : AppCompatActivity() {
    private lateinit var input: EditText
    private lateinit var pill: TextView
    private lateinit var head: TextView
    private lateinit var msg: TextView
    private lateinit var btn: TextView
    private lateinit var reqBox: LinearLayout
    private lateinit var reqText: TextView
    private var busy = false
    private lateinit var freeBtn: TextView
    private lateinit var freeHint: TextView
    private var freeBusy = false

    private val cBg = Color.parseColor("#F4F1EA")
    private val cCard = Color.parseColor("#FFFFFF")
    private val cLine = Color.parseColor("#E4E0D6")
    private val cText = Color.parseColor("#16231E")
    private val cMuted = Color.parseColor("#6B756F")
    private val cBlue = Color.parseColor("#0F9D6E")

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun shape(fill: Int, radius: Int, stroke: Int = 0) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = radius * resources.displayMetrics.density
        if (stroke != 0) setStroke(px(1), stroke)
    }

    private fun label(t: String, size: Float, color: Int, bold: Boolean = false, center: Boolean = true) =
        TextView(this).apply {
            text = t; textSize = size; setTextColor(color)
            gravity = if (center) Gravity.CENTER else Gravity.START
            if (bold) setTypeface(typeface, Typeface.BOLD)
        }

    private fun button(t: String, primary: Boolean, onClick: () -> Unit) =
        label(t, 15f, if (primary) Color.WHITE else cText, true).apply {
            background = if (primary) shape(Color.parseColor("#0F9D6E"), 16)
            else shape(Color.TRANSPARENT, 16, cLine)
            setPadding(px(14), px(15), px(14), px(15))
            setOnClickListener { onClick() }
        }

    private fun copyIcon(onClick: () -> Unit) = ImageView(this).apply {
        setImageResource(R.drawable.ic_copy)
        setColorFilter(cText)
        background = shape(Color.TRANSPARENT, 12, cLine)
        setPadding(px(10), px(10), px(10), px(10))
        setOnClickListener { onClick() }
    }

    private fun showRequest(code: String) {
        if (code.isEmpty()) {
            reqBox.visibility = View.GONE
        } else {
            reqText.text = code.chunked(4).joinToString(" ")
            reqBox.visibility = View.VISIBLE
        }
    }

    private fun clipboard() = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    private fun copyText(label: String, text: String) {
        clipboard().setPrimaryClip(ClipData.newPlainText(label, text))
        Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply { isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true }

        val st = License.status(this)
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(px(22), px(32), px(22), px(28))
        }
        val scroll = ScrollView(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(Color.parseColor("#DDEFE6"), Color.parseColor("#F7F5EF"), cBg)
            )
            isFillViewport = true
            addView(col, LinearLayout.LayoutParams(-1, -2))
        }

        // logo + name
        col.addView(
            label("V", 26f, Color.WHITE, true).apply {
                background = shape(Color.parseColor("#0F9D6E"), 26)
                elevation = 14 * resources.displayMetrics.density
            }, LinearLayout.LayoutParams(px(64), px(64))
        )
        col.addView(label("Vidro", 25f, cText, true).apply { setPadding(0, px(16), 0, px(2)) })
        col.addView(label("Video downloader", 13f, cMuted).apply { setPadding(0, 0, 0, px(22)) })

        // status card
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = shape(cCard, 26, cLine)
            setPadding(px(20), px(22), px(20), px(20))
        }
        pill = label("", 13f, cText, true).apply { setPadding(px(14), px(6), px(14), px(6)) }
        card.addView(pill, LinearLayout.LayoutParams(-2, -2))
        head = label("", 18f, cText, true).apply { setPadding(0, px(12), 0, 0) }
        card.addView(head, LinearLayout.LayoutParams(-1, -2))
        msg = label("", 14f, cMuted).apply { setPadding(0, px(6), 0, px(16)); setLineSpacing(0f, 1.15f) }
        card.addView(msg, LinearLayout.LayoutParams(-1, -2))

        // key box with a Paste button
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = shape(Color.parseColor("#F7F5EF"), 16, Color.parseColor("#D9D4C7"))
            setPadding(px(16), px(2), px(6), px(2))
        }
        input = EditText(this).apply {
            hint = "License key or recovery code"
            // never show the old key here: after a log out / expiry the customer enters the key again
            setTextColor(cText)
            setHintTextColor(Color.parseColor("#9AA39D"))
            textSize = 14f
            isSingleLine = true
            setBackgroundColor(Color.TRANSPARENT)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_ACTION_DONE
            setOnEditorActionListener { _, _, _ -> activate(); true }
        }
        box.addView(input, LinearLayout.LayoutParams(0, px(38), 1f))
        box.addView(
            label("Paste", 14f, cBlue, true).apply {
                setPadding(px(14), px(10), px(14), px(10))
                setOnClickListener { pasteFromClipboard() }
            }, LinearLayout.LayoutParams(-2, -2)
        )
        card.addView(box, LinearLayout.LayoutParams(-1, -2))

        btn = button("Activate", true) { activate() }
        card.addView(btn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(12) })

        // free key (watch ads) - shown only when the server has it switched on
        freeBtn = button("Get free key", false) { getFreeKey() }.apply { visibility = View.GONE }
        card.addView(freeBtn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
        freeHint = label("", 11f, cMuted).apply { visibility = View.GONE; setPadding(0, px(8), 0, 0) }
        card.addView(freeHint, LinearLayout.LayoutParams(-1, -2))
        col.addView(card, LinearLayout.LayoutParams(-1, -2))

        // request code (appears after "key already in use")
        reqBox = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = shape(cCard, 16, cLine)
            setPadding(px(16), px(12), px(12), px(12))
            visibility = View.GONE
        }
        val reqCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        reqCol.addView(label("Request code - send this to the person who gave you the key", 11f, cMuted, true, false))
        reqText = label("", 23f, cText, true, false).apply { letterSpacing = 0.08f }
        reqCol.addView(reqText)
        reqBox.addView(reqCol, LinearLayout.LayoutParams(0, -2, 1f))
        reqBox.addView(
            copyIcon { copyText("Request code", reqText.text.toString().replace(" ", "")) },
            LinearLayout.LayoutParams(px(35), px(35))
        )
        col.addView(reqBox, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })

        // push everything below to the bottom of the screen
        col.addView(View(this), LinearLayout.LayoutParams(-1, 0, 1f))

        // small device id at the bottom
        val dev = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(4), 0, px(4), 0)
        }
        val devText = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        devText.addView(label("Device ID", 9f, cMuted, true, false))
        devText.addView(label(License.deviceId(this), 10f, cMuted, false, false))
        dev.addView(devText, LinearLayout.LayoutParams(0, -2, 1f))
        dev.addView(
            copyIcon { copyText("Device ID", License.deviceId(this@LicenseActivity)) }.apply {
                setPadding(px(4), px(4), px(4), px(4))
            },
            LinearLayout.LayoutParams(px(22), px(22)).apply { leftMargin = px(6) }
        )
        col.addView(dev, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(28) })
        setContentView(scroll)
        loadFreeInfo()
        if (!intent.getBooleanExtra("loggedOut", false)) autoStoredKey(st)

        // what to tell the user right now
        val last = License.lastReason(this)
        if (last?.first == "devices") showRequest(License.lastRequest(this))
        when {
            st == License.Status.EXPIRED -> renderReason("expired", "")
            st == License.Status.STALE -> render("warn", "VERIFYING", "Verifying license",
                "Connect to the internet to verify your license.")
            last != null -> renderReason(last.first, last.second)
            else -> render("info", "LICENSE", "Activate Vidro", "Paste your license key to continue.")
        }
        if (st == License.Status.STALE) activate(true)
    }

    /** kind: info / warn / bad */
    private fun render(kind: String, pillText: String, headText: String, body: String) {
        val (fg, tint) = when (kind) {
            "bad" -> Pair("#C0392B", "#1FC0392B")
            "warn" -> Pair("#A86A12", "#26A86A12")
            else -> Pair("#0B7A55", "#1F0B7A55")
        }
        pill.text = "● $pillText"
        pill.setTextColor(Color.parseColor(fg))
        pill.background = shape(Color.parseColor(tint), 99)
        head.text = headText
        msg.text = body
    }

    private fun renderReason(code: String, message: String) {
        when (code) {
            "revoked" -> render("bad", "LOCKED", "Key expired",
                "")
            "expired" -> render("bad", "LOCKED", "Key expired",
                "")
            "invalid" -> render("bad", "LOCKED", "Invalid key",
                "This key was not found. Check that you pasted it fully.")
            "reset" -> render("warn", "SIGNED OUT", "Signed out",
                "This phone was signed out by the admin. Tap Activate to sign in again.")
            "devices" -> render("warn", "IN USE", "Key already in use",
                "This key is already used on another phone. If you reset or changed your phone, send the request code below to the person who gave you the key so they can authorize this phone.")
            "recovery" -> render("warn", "RECOVERY", "Recovery code not accepted", message)
            "config", "sig", "server" -> render("bad", "SERVER", "Server error", Err.TRY + (if (message.isNotBlank()) "\n(" + message.take(160) + ")" else ""))
            else -> render("warn", "ERROR", "Could not activate", Err.TRY)
        }
    }

    private fun renderNetwork(r: License.Result.NetworkError) {
        if (r.online) {
            render("warn", "SERVER", "Server error", Err.TRY + "\n(" + r.why + ")")
        } else {
            render("warn", "OFFLINE", "No internet connection",
                "Turn on mobile data or Wi-Fi, then tap Activate again.")
        }
    }

    private fun pasteFromClipboard() {
        val t = clipboard().primaryClip?.takeIf { it.itemCount > 0 }
            ?.getItemAt(0)?.coerceToText(this)?.toString().orEmpty()
        val found = License.extractRecovery(t) ?: License.extractKey(t) ?: t.trim()
        if (found.isEmpty()) {
            Toast.makeText(this, "Clipboard is empty", Toast.LENGTH_SHORT).show()
            return
        }
        input.setText(found.uppercase())
        input.setSelection(input.text.length)
    }

    private fun activate(auto: Boolean = false) {
        if (busy) return
        busy = true
        btn.text = "Checking..."
        // automatic re-check uses the saved key silently; a manual tap uses only what the person typed
        val key: String? = if (auto) null else input.text.toString()
        thread {
            val r = License.activate(applicationContext, key, auto)
            runOnUiThread {
                busy = false
                btn.text = "Activate"
                when (r) {
                    is License.Result.Ok -> {
                        License.clearFails(this@LicenseActivity)
                        proceed()
                    }
                    is License.Result.Rejected -> {
                        showRequest(if (r.code == "devices") r.req else "")
                        renderReason(r.code, r.message)
                    }
                    is License.Result.NetworkError -> renderNetwork(r)
                }
            }
        }
    }

    // ---- free key: watch ads, get a key for 1 hour (watch again when it ends) ----
    private fun loadFreeInfo() {
        val c = applicationContext
        thread {
            val info = FreeKey.status(c) ?: return@thread
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                val have = info.claimed && info.key.isNotEmpty()
                if (!have && !(info.enabled && !info.capped)) return@runOnUiThread
                freeBtn.visibility = View.VISIBLE
                freeHint.visibility = View.VISIBLE
                if (have) {
                    val left = if (info.expires > info.now && info.now > 0) ((info.expires - info.now) / 60000L).coerceAtLeast(1L) else 0L
                    freeBtn.text = "Use your free key"
                    freeHint.text = if (left > 0) "Your free key is active · about $left min left. When it ends, watch the ads again for a new one."
                        else "Your free key is active."
                } else {
                    val m = info.minutes
                    val dur = if (m % 60 == 0) (m / 60).toString() + (if (m == 60) " hour" else " hours") else "$m minutes"
                    freeBtn.text = "Get free key"
                    freeHint.text = "Watch ${info.ads} short ads · the key works for $dur"
                }
            }
        }
    }

    /** Locked: if the invite key store holds a waiting key, use it automatically. */
    private fun autoStoredKey(st: License.Status) {
        if (st == License.Status.STALE) return          // still verifying the current key
        val c = applicationContext
        thread {
            val s = Invite.status(c) ?: return@thread
            val k = s.keys.firstOrNull { it.status == "unused" }?.key ?: return@thread
            runOnUiThread {
                if (isFinishing || busy || freeBusy) return@runOnUiThread
                Toast.makeText(this, "Using a key from your invite store...", Toast.LENGTH_LONG).show()
                useFreeKey(k)
            }
        }
    }

    private fun freeFail(m: String) {
        freeBusy = false
        freeBtn.text = "Get free key"
        Toast.makeText(this, m, Toast.LENGTH_LONG).show()
    }

    private fun useFreeKey(k: String) {
        freeBusy = false
        freeBtn.text = "Get free key"
        input.setText(k)
        activate()
    }

    private fun getFreeKey() {
        if (busy || freeBusy) return
        freeBusy = true
        freeBtn.text = "Please wait..."
        val c = applicationContext
        thread {
            val info = FreeKey.status(c)
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                when {
                    info == null -> freeFail(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    info.claimed && info.key.isNotEmpty() -> useFreeKey(info.key)
                    !info.enabled -> freeFail("Free keys are not available right now.")
                    info.capped -> freeFail("Today's free keys are finished. Try again tomorrow.")
                    else -> beginAds(info)
                }
            }
        }
    }

    private fun beginAds(info: FreeKey.Info) {
        val c = applicationContext
        thread {
            val r = FreeKey.start(c)
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                if (r == null) { freeFail("Cannot reach the server. Check your internet."); return@runOnUiThread }
                if (!r.optBoolean("ok")) {
                    val k = r.optString("key")
                    if (r.optBoolean("claimed") && k.isNotEmpty()) useFreeKey(k)
                    else freeFail(r.optString("error").ifEmpty { "Free keys are not available right now." })
                    return@runOnUiThread
                }
                FreeAds(
                    this, info,
                    progress = { n, total ->
                        freeBtn.text = if (n < total) "Watching ad ${n + 1} of $total..." else "Almost done..."
                    },
                    finished = { ok, msg -> if (ok) claimKey(info.ads) else freeFail(msg) },
                ).begin()
            }
        }
    }

    private fun claimKey(n: Int) {
        freeBtn.text = "Getting your key..."
        val c = applicationContext
        thread {
            val r = FreeKey.claim(c, n)
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                val k = r?.optString("key").orEmpty()
                if (r != null && r.optBoolean("ok") && k.isNotEmpty()) useFreeKey(k)
                else freeFail(r?.optString("error")?.ifEmpty { null } ?: "Cannot reach the server. Check your internet.")
            }
        }
    }

    private fun proceed() {
        Toast.makeText(this, "Activated · " + License.timeLeftText(this), Toast.LENGTH_LONG).show()
        // first time only: ask for a friend's invite code (can be skipped)
        if (Invite.promptDone(this)) goNext() else askInviteCode()
    }

    private var inviteDialog: android.app.AlertDialog? = null

    override fun onDestroy() {
        inviteDialog?.dismiss()
        super.onDestroy()
    }

    /** One-time "Have an invite code?" card shown right after the key is accepted. Skip or Apply, then the app opens. */
    private fun askInviteCode() {
        val c = applicationContext
        // came through a friend's invite link: the code is already on the clipboard, apply it without asking
        val linked = Invite.codeFromClipboard(c)
        if (linked != null) {
            Toast.makeText(this, "Adding your friend's invite...", Toast.LENGTH_SHORT).show()
            thread {
                val r = Invite.apply(c, linked)
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    if (r.first || r.second.contains("already used", ignoreCase = true)) {
                        Invite.markPromptDone(c)
                        Invite.clearClipboardCode(c)
                        Toast.makeText(this, r.second, Toast.LENGTH_LONG).show()
                        goNext()
                    } else showInviteCard(c, linked)      // could not apply: let the person see / retype it
                }
            }
            return
        }
        showInviteCard(c, "")
    }

    private fun showInviteCard(c: Context, prefill: String) {
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(cCard, 22, cLine)
            setPadding(px(22), px(22), px(22), px(16))
        }
        card.addView(label("Have an invite code?", 19f, cText, true))
        card.addView(label("If a friend invited you, enter their code so they get a free day. You can skip this.", 13f, cMuted)
            .apply { setPadding(0, px(6), 0, px(14)); setLineSpacing(0f, 1.1f) })
        val field = EditText(this).apply {
            hint = "Invite code"
            setText(prefill)
            setTextColor(cText)
            setHintTextColor(Color.parseColor("#9AA39D"))
            textSize = 15f
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            background = shape(Color.parseColor("#F7F5EF"), 14, Color.parseColor("#D9D4C7"))
            setPadding(px(14), px(12), px(14), px(12))
        }
        card.addView(field, LinearLayout.LayoutParams(-1, -2))

        var working = false
        val applyBtn = button("Apply code", true) {
            val code = field.text.toString().trim()
            if (working) return@button
            if (code.isEmpty()) {
                Toast.makeText(this, "Enter the invite code, or tap Skip", Toast.LENGTH_SHORT).show()
                return@button
            }
            working = true
            thread {
                val r = Invite.apply(c, code)
                runOnUiThread {
                    working = false
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    Toast.makeText(this, r.second, Toast.LENGTH_LONG).show()
                    // accepted, or this phone already used a code: do not ask again
                    if (r.first || r.second.contains("already used", ignoreCase = true)) {
                        Invite.markPromptDone(c)
                        inviteDialog?.dismiss()
                        goNext()
                    }
                }
            }
        }
        card.addView(applyBtn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })
        val skipBtn = button("Skip", false) {
            Invite.markPromptDone(c)
            inviteDialog?.dismiss()
            goNext()
        }
        card.addView(skipBtn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })

        val d = android.app.AlertDialog.Builder(this).setView(card).setCancelable(false).create()
        d.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        inviteDialog = d
        d.show()
        d.window?.setLayout((resources.displayMetrics.widthPixels * 0.9f).toInt(), android.view.WindowManager.LayoutParams.WRAP_CONTENT)
    }

    private fun goNext() {
        val next: Intent? = if (Build.VERSION.SDK_INT >= 33)
            intent.getParcelableExtra("next", Intent::class.java)
        else @Suppress("DEPRECATION") intent.getParcelableExtra("next")
        // after a new key the app always opens on the main page. The screen that was open when the key ran out
        // (for example Downloads) is not reopened; only a link shared to the main page is kept.
        val toMain = next != null && next.component?.className == MainActivity::class.java.name
        startActivity((if (toMain) next!! else Intent(this, MainActivity::class.java)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        finish()
    }
}
