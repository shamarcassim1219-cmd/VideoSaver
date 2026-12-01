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
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.util.Base64
import android.view.Gravity
import android.view.inputmethod.EditorInfo
import android.widget.EditText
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
    const val SERVER = "https://vidro-license.shamarcassim05.workers.dev"

    /** Optional: your WhatsApp number with country code, digits only (e.g. "94771234567"). Empty = share sheet. */
    const val SUPPORT_WHATSAPP = ""

    private const val PUBLIC_KEY = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEzgSv0o2YEiX0uSp5SeeZEaL5dzawyRkSatFWe0WcXoEVG78PttX7X5nAvlj7PdYi4SlemmRXJwrwoZkNNf9/Ig=="

    private const val PREFS = "license"
    private const val RECHECK_MS = 15L * 60_000      // ask the server every 15 minutes (so "Expire now" bites quickly)
    private const val OFFLINE_GRACE_MS = 3L * 24 * 3600_000 // must go online at least every 3 days

    private val KEY_RE = Regex("VID(?:-[A-Z0-9]{4}){4}")
    private val REC_RE = Regex("REC-[A-Z0-9]{4}-[A-Z0-9]{4}")

    /** Answers from the server that definitely mean "this key is no good": the app locks and says why. */
    private val FINAL_CODES = setOf("invalid", "revoked", "expired", "devices")

    enum class Status { OK, NONE, EXPIRED, STALE }
    sealed class Result {
        object Ok : Result()
        class Rejected(val message: String, val code: String = "") : Result()
        class NetworkError(val host: String, val online: Boolean, val why: String) : Result()
    }

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun deviceId(c: Context): String {
        val id = Settings.Secure.getString(c.contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown"
        val h = MessageDigest.getInstance("SHA-256").digest((id + c.packageName).toByteArray())
        return h.joinToString("") { "%02x".format(it) }.substring(0, 32)
    }

    fun savedKey(c: Context): String = prefs(c).getString("key", "") ?: ""

    /** Why the app was locked last time: (server code, message), or null. */
    fun lastReason(c: Context): Pair<String, String>? {
        val p = prefs(c)
        val code = p.getString("lastCode", null) ?: return null
        return Pair(code, p.getString("lastMsg", "") ?: "")
    }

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
     * key may also be a recovery code (REC-XXXX-XXXX) that support gave you after a phone reset.
     */
    fun activate(c: Context, key: String?): Result {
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
            conn.connectTimeout = 10_000
            conn.readTimeout = 10_000
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            val body = JSONObject().put("device", dev)
            if (rec != null) body.put("recovery", rec) else body.put("key", k)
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
                if (j.optString("d") != dev || (rec == null && serverKey != k)) {
                    return Result.Rejected("Invalid server response", "sig")
                }
                val t = maxOf(now(c), j.optLong("t", 0))
                prefs(c).edit()
                    .putString("key", serverKey).putString("payload", payload).putString("sig", sig)
                    .remove("lastCode").remove("lastMsg")
                    .putLong("lastOk", t).putLong("maxSeen", t).apply()
                Result.Ok
            } else {
                val code = r.optString("code")
                val msg = r.optString("error", "Rejected")
                val e = prefs(c).edit()
                if (code in FINAL_CODES) {
                    // the key itself is dead: lock the app and remember why, so the lock screen can say it
                    e.putString("lastCode", code).putString("lastMsg", msg)
                    if (rec == null) {
                        e.putString("key", k).remove("payload").remove("sig").remove("lastOk")
                    }
                }
                e.apply()
                Result.Rejected(msg, code)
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
    fun refreshIfDue(a: Activity) {
        val c = a.applicationContext
        if (System.currentTimeMillis() - prefs(c).getLong("lastOk", 0) < RECHECK_MS) return
        thread {
            if (activate(c, null) is Result.Rejected) {
                a.runOnUiThread { if (!a.isFinishing) a.requireLicense() }
            }
        }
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

/** Put at the top of onCreate / onResume. Returns false (and opens the lock screen) when not licensed. */
fun Activity.requireLicense(): Boolean {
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
    private lateinit var helpHead: TextView
    private lateinit var helpBody: TextView
    private var busy = false

    private val cBg = Color.parseColor("#0B0D12")
    private val cCard = Color.parseColor("#14171E")
    private val cLine = Color.parseColor("#232834")
    private val cText = Color.parseColor("#E8EAF0")
    private val cMuted = Color.parseColor("#8A94A8")
    private val cBlue = Color.parseColor("#3D7BFF")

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
            background = if (primary) shape(cBlue, 14) else shape(Color.TRANSPARENT, 14, cLine)
            setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { onClick() }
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

        val st = License.status(this)
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(px(22), px(40), px(22), px(28))
        }
        val scroll = ScrollView(this).apply {
            setBackgroundColor(cBg)
            isFillViewport = true
            addView(col, LinearLayout.LayoutParams(-1, -2))
        }

        // logo + name
        col.addView(
            label("V", 30f, Color.WHITE, true).apply {
                background = GradientDrawable(
                    GradientDrawable.Orientation.TL_BR,
                    intArrayOf(Color.parseColor("#3D7BFF"), Color.parseColor("#8A4DFF"))
                ).apply { cornerRadius = 20 * resources.displayMetrics.density }
            }, LinearLayout.LayoutParams(px(68), px(68))
        )
        col.addView(label("Vidro", 26f, cText, true).apply { setPadding(0, px(14), 0, px(18)) })

        // status card
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = shape(cCard, 20, cLine)
            setPadding(px(18), px(18), px(18), px(18))
        }
        pill = label("", 13f, cText, true).apply { setPadding(px(14), px(6), px(14), px(6)) }
        card.addView(pill, LinearLayout.LayoutParams(-2, -2))
        head = label("", 20f, cText, true).apply { setPadding(0, px(12), 0, 0) }
        card.addView(head, LinearLayout.LayoutParams(-1, -2))
        msg = label("", 14f, cMuted).apply { setPadding(0, px(6), 0, px(16)); setLineSpacing(0f, 1.15f) }
        card.addView(msg, LinearLayout.LayoutParams(-1, -2))

        // key box with a Paste button
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = shape(Color.parseColor("#0F1218"), 14, cLine)
            setPadding(px(14), px(2), px(6), px(2))
        }
        input = EditText(this).apply {
            hint = "License key or recovery code"
            setText(License.savedKey(this@LicenseActivity))
            setTextColor(cText)
            setHintTextColor(Color.parseColor("#667085"))
            textSize = 16f
            isSingleLine = true
            setBackgroundColor(Color.TRANSPARENT)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_ACTION_DONE
            setOnEditorActionListener { _, _, _ -> activate(); true }
        }
        box.addView(input, LinearLayout.LayoutParams(0, px(48), 1f))
        box.addView(
            label("Paste", 14f, cBlue, true).apply {
                setPadding(px(14), px(10), px(14), px(10))
                setOnClickListener { pasteFromClipboard() }
            }, LinearLayout.LayoutParams(-2, -2)
        )
        card.addView(box, LinearLayout.LayoutParams(-1, -2))

        btn = button("Activate", true) { activate() }
        card.addView(btn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(12) })
        col.addView(card, LinearLayout.LayoutParams(-1, -2))

        // support card
        val help = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(cCard, 20, cLine)
            setPadding(px(18), px(16), px(18), px(16))
        }
        helpHead = label("Need help?", 15f, cText, true, false)
        help.addView(helpHead)
        helpBody = label("", 13f, cMuted, false, false).apply { setPadding(0, px(4), 0, px(12)); setLineSpacing(0f, 1.15f) }
        help.addView(helpBody)
        val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row.addView(button("Copy message", false) { copyText("Vidro support", supportText()) },
            LinearLayout.LayoutParams(0, -2, 1f).apply { rightMargin = px(6) })
        row.addView(button("Contact support", true) { sendToSupport() },
            LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(6) })
        help.addView(row, LinearLayout.LayoutParams(-1, -2))
        help.addView(
            label("Device ID: " + License.deviceId(this), 11f, cMuted).apply {
                setPadding(0, px(12), 0, 0)
                setOnClickListener { copyText("Device ID", License.deviceId(this@LicenseActivity)) }
            }
        )
        col.addView(help, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })
        setContentView(scroll)

        // what to tell the user right now
        val last = License.lastReason(this)
        when {
            st == License.Status.EXPIRED -> renderReason("expired", "")
            st == License.Status.STALE -> render("warn", "VERIFYING", "Verifying license",
                "Connect to the internet to verify your license.", "Need help?", HELP_GENERIC)
            last != null -> renderReason(last.first, last.second)
            else -> render("info", "LICENSE", "Activate Vidro", "Paste your license key to continue.",
                "Problem activating?", HELP_GENERIC)
        }
        if (st == License.Status.STALE) activate()
    }

    /** kind: info / warn / bad */
    private fun render(kind: String, pillText: String, headText: String, body: String, hHead: String, hBody: String) {
        val (fg, tint) = when (kind) {
            "bad" -> Pair("#FF6B78", "#33FF6B78")
            "warn" -> Pair("#FFB547", "#33FFB547")
            else -> Pair("#6EA2FF", "#333D7BFF")
        }
        pill.text = "● $pillText"
        pill.setTextColor(Color.parseColor(fg))
        pill.background = shape(Color.parseColor(tint), 99)
        head.text = headText
        msg.text = body
        helpHead.text = hHead
        helpBody.text = hBody
    }

    private fun renderReason(code: String, message: String) {
        when (code) {
            "revoked" -> render("bad", "LOCKED", "Key expired",
                "This key was expired by the admin, so Vidro is locked. Contact support to get a new key.",
                "Contact support", HELP_NEW_KEY)
            "expired" -> render("bad", "LOCKED", "Key expired",
                "The time on this key is over, so Vidro is locked. Contact support to get a new key.",
                "Contact support", HELP_NEW_KEY)
            "invalid" -> render("bad", "LOCKED", "Invalid key",
                "This key was not found. Check that you pasted it fully, or contact support.",
                "Contact support", HELP_GENERIC)
            "devices" -> render("warn", "IN USE", "Key already in use",
                "This key is already used on another phone, so it cannot be used here. If that was your old phone, or you reset this phone, contact support.",
                "Reset or changed your phone?", HELP_RECOVERY)
            "recovery" -> render("warn", "RECOVERY", "Recovery code not accepted",
                message, "Need a new recovery code?", HELP_RECOVERY)
            "config", "sig", "server" -> render("bad", "SERVER", "Server problem",
                message, "Contact support", HELP_GENERIC)
            else -> render("warn", "ERROR", "Could not activate", message, "Contact support", HELP_GENERIC)
        }
    }

    private fun renderNetwork(r: License.Result.NetworkError) {
        if (r.online) {
            render("warn", "SERVER", "Cannot reach the license server",
                "Your internet works, but the license server (${r.host}) did not answer (${r.why}). Try again in a minute. If it keeps happening, contact support.",
                "Contact support", HELP_GENERIC)
        } else {
            render("warn", "OFFLINE", "No internet connection",
                "Turn on mobile data or Wi-Fi, then tap Activate again.",
                "Need help?", HELP_GENERIC)
        }
    }

    private companion object {
        const val HELP_GENERIC = "Send us the message below and we will sort it out. It contains your key and phone ID."
        const val HELP_NEW_KEY = "Send us the message below to get a new key. When you have it, paste it in the box above and tap Activate."
        const val HELP_RECOVERY = "Send us the message below. You will get a recovery code back. Paste it in the box above and tap Activate."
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

    private fun supportText(): String {
        val typed = License.extractKey(input.text.toString())
        val key = typed ?: License.savedKey(this)
        val why = License.lastReason(this)?.first ?: "-"
        return "Vidro support request\n" +
            "Key: " + (if (key.isEmpty()) "(none)" else key) + "\n" +
            "Device: " + License.deviceId(this) + "\n" +
            "Status: " + why + "\n"
    }

    private fun sendToSupport() {
        val text = supportText()
        try {
            if (License.SUPPORT_WHATSAPP.isNotEmpty()) {
                startActivity(Intent(Intent.ACTION_VIEW,
                    Uri.parse("https://wa.me/" + License.SUPPORT_WHATSAPP + "?text=" + Uri.encode(text))))
            } else {
                val i = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                startActivity(Intent.createChooser(i, "Send to support"))
            }
        } catch (e: Exception) {
            copyText("Vidro support", text)
        }
    }

    private fun activate() {
        if (busy) return
        busy = true
        btn.text = "Checking..."
        val key = input.text.toString()
        thread {
            val r = License.activate(applicationContext, key)
            runOnUiThread {
                busy = false
                btn.text = "Activate"
                when (r) {
                    is License.Result.Ok -> proceed()
                    is License.Result.Rejected -> renderReason(r.code, r.message)
                    is License.Result.NetworkError -> renderNetwork(r)
                }
            }
        }
    }

    private fun proceed() {
        Toast.makeText(this, "Activated · " + License.timeLeftText(this), Toast.LENGTH_LONG).show()
        val next: Intent? = if (Build.VERSION.SDK_INT >= 33)
            intent.getParcelableExtra("next", Intent::class.java)
        else @Suppress("DEPRECATION") intent.getParcelableExtra("next")
        startActivity((next ?: Intent(this, MainActivity::class.java)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        finish()
    }
}
