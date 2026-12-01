package com.shamar.videosaver

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.util.Base64
import android.view.Gravity
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject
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
    /** TODO: put YOUR Deno Deploy address here (no trailing slash). */
    const val SERVER = "https://vidro-license.shamarcassim05.workers.dev"

    private const val PUBLIC_KEY = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEzgSv0o2YEiX0uSp5SeeZEaL5dzawyRkSatFWe0WcXoEVG78PttX7X5nAvlj7PdYi4SlemmRXJwrwoZkNNf9/Ig=="

    private const val PREFS = "license"
    private const val RECHECK_MS = 6L * 3600_000      // ask the server every 6 hours
    private const val OFFLINE_GRACE_MS = 3L * 24 * 3600_000 // must go online at least every 3 days

    enum class Status { OK, NONE, EXPIRED, STALE }
    sealed class Result {
        object Ok : Result()
        class Rejected(val message: String) : Result()
        object NetworkError : Result()
    }

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun deviceId(c: Context): String {
        val id = Settings.Secure.getString(c.contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown"
        val h = MessageDigest.getInstance("SHA-256").digest((id + c.packageName).toByteArray())
        return h.joinToString("") { "%02x".format(it) }.substring(0, 32)
    }

    fun savedKey(c: Context): String = prefs(c).getString("key", "") ?: ""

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

    /** Days left, or -1 for lifetime / unknown. */
    fun daysLeft(c: Context): Long {
        val payload = prefs(c).getString("payload", null) ?: return -1
        val exp = try { JSONObject(payload).optLong("exp", 0) } catch (e: Exception) { 0 }
        return if (exp <= 0) -1 else maxOf(0, (exp - now(c)) / 86_400_000)
    }

    /** Call from a background thread. key = null re-checks the saved key. */
    fun activate(c: Context, key: String?): Result {
        val k = (key ?: savedKey(c)).trim().uppercase()
        if (k.isEmpty()) return Result.Rejected("Enter your license key")
        val dev = deviceId(c)
        return try {
            val conn = URL("$SERVER/api/activate").openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.connectTimeout = 10_000
            conn.readTimeout = 10_000
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.use {
                it.write(JSONObject().put("key", k).put("device", dev).toString().toByteArray())
            }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() } ?: ""
            val r = JSONObject(text)
            if (r.optBoolean("ok")) {
                val payload = r.getString("payload")
                val sig = r.getString("sig")
                val j = JSONObject(payload)
                if (!verify(payload, sig) || j.optString("d") != dev || j.optString("k") != k) {
                    return Result.Rejected("Invalid server response")
                }
                val t = maxOf(now(c), j.optLong("t", 0))
                prefs(c).edit()
                    .putString("key", k).putString("payload", payload).putString("sig", sig)
                    .putLong("lastOk", t).putLong("maxSeen", t).apply()
                Result.Ok
            } else {
                if (r.optString("code") != "bad") {
                    prefs(c).edit().putString("key", k).remove("payload").remove("sig").remove("lastOk").apply()
                }
                Result.Rejected(r.optString("error", "Rejected"))
            }
        } catch (e: Exception) {
            Result.NetworkError
        }
    }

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
    private lateinit var msg: TextView
    private lateinit var btn: TextView
    private var busy = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        fun bg(fill: Int, r: Float) = GradientDrawable().apply { setColor(fill); cornerRadius = r * dp }

        val st = License.status(this)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#0F1115"))
            setPadding(px(28), px(28), px(28), px(28))
        }
        fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
            text = t; textSize = size; setTextColor(color); gravity = Gravity.CENTER
            if (bold) setTypeface(typeface, Typeface.BOLD)
        }
        root.addView(tv("Vidro", 30f, Color.WHITE, true))
        msg = tv(
            when (st) {
                License.Status.EXPIRED -> "Your license has expired.\nContact the seller for a new key, then tap Activate."
                License.Status.STALE -> "Please connect to the internet to verify your license."
                else -> "Enter your license key to continue."
            }, 15f, Color.parseColor("#AAB4C8")
        ).apply { setPadding(0, px(10), 0, px(22)) }
        root.addView(msg)

        input = EditText(this).apply {
            hint = "VID-XXXX-XXXX-XXXX-XXXX"
            setText(License.savedKey(this@LicenseActivity))
            setTextColor(Color.WHITE)
            setHintTextColor(Color.parseColor("#667085"))
            textSize = 16f
            gravity = Gravity.CENTER
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            background = bg(Color.parseColor("#181B21"), 12f)
            setPadding(px(14), px(14), px(14), px(14))
        }
        root.addView(input, LinearLayout.LayoutParams(-1, -2))

        btn = tv("Activate", 16f, Color.WHITE, true).apply {
            background = bg(Color.parseColor("#2B6CFF"), 12f)
            setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { activate() }
        }
        root.addView(btn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })

        root.addView(
            tv("Device: " + License.deviceId(this).take(8), 12f, Color.parseColor("#667085"))
                .apply { setPadding(0, px(24), 0, 0) }
        )
        setContentView(root)

        if (st == License.Status.STALE) activate()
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
                    is License.Result.Rejected -> { msg.text = r.message; msg.setTextColor(Color.parseColor("#FF7B86")) }
                    License.Result.NetworkError -> { msg.text = "No connection. Check your internet and try again."; msg.setTextColor(Color.parseColor("#FF7B86")) }
                }
            }
        }
    }

    private fun proceed() {
        val next: Intent? = if (Build.VERSION.SDK_INT >= 33)
            intent.getParcelableExtra("next", Intent::class.java)
        else @Suppress("DEPRECATION") intent.getParcelableExtra("next")
        startActivity((next ?: Intent(this, MainActivity::class.java)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        finish()
    }
}
