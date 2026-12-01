package com.shamar.videosaver

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/** Sends support requests to the license server and reads the admin's reply. */
object Support {
    val CATS = listOf(
        "device" to "I changed or reset my phone",
        "key" to "My key is not working",
        "renew" to "My key expired / I want to renew",
        "payment" to "Payment or buying a key",
        "other" to "Something else"
    )

    private fun prefs(c: Context) = c.getSharedPreferences("support", Context.MODE_PRIVATE)
    fun savedContact(c: Context): String = prefs(c).getString("contact", "") ?: ""
    fun saveContact(c: Context, v: String) { prefs(c).edit().putString("contact", v).apply() }
    fun seenId(c: Context): String = prefs(c).getString("seen", "") ?: ""
    fun markSeen(c: Context, id: String) { prefs(c).edit().putString("seen", id).apply() }

    private fun post(path: String, body: JSONObject): JSONObject? = try {
        val conn = URL(License.SERVER + path).openConnection() as HttpURLConnection
        conn.requestMethod = "POST"
        conn.connectTimeout = 10_000
        conn.readTimeout = 10_000
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/json")
        conn.outputStream.use { it.write(body.toString().toByteArray()) }
        val http = conn.responseCode
        val text = (if (http in 200..299) conn.inputStream else conn.errorStream)
            ?.bufferedReader()?.use { it.readText() } ?: ""
        JSONObject(text)
    } catch (e: Exception) {
        null
    }

    private fun appVersion(c: Context): String = try {
        c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: ""
    } catch (e: Exception) {
        ""
    }

    /** Call from a background thread. Returns the server answer, or null when there is no connection. */
    fun send(c: Context, category: String, key: String, message: String, contact: String): JSONObject? {
        val last = License.lastReason(c)
        val info = JSONObject()
            .put("model", Build.MANUFACTURER + " " + Build.MODEL)
            .put("android", Build.VERSION.RELEASE)
            .put("app", appVersion(c))
            .put("code", last?.first ?: "")
            .put("err", last?.second ?: "")
            .put("req", License.lastRequest(c))
        val body = JSONObject()
            .put("device", License.deviceId(c))
            .put("key", key)
            .put("category", category)
            .put("message", message)
            .put("contact", contact)
            .put("info", info)
        return post("/api/support", body)
    }

    /** Latest request of this phone: {id, status, reply, ...} or null. Call from a background thread. */
    fun status(c: Context): JSONObject? {
        val r = post("/api/support/status", JSONObject().put("device", License.deviceId(c))) ?: return null
        return r.optJSONObject("ticket")
    }
}

class SupportActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#0B0D12")
    private val cCard = Color.parseColor("#14171E")
    private val cLine = Color.parseColor("#232834")
    private val cText = Color.parseColor("#E8EAF0")
    private val cMuted = Color.parseColor("#8A94A8")
    private val cBlue = Color.parseColor("#3D7BFF")

    private var cat = "key"
    private val chips = ArrayList<Pair<String, TextView>>()
    private lateinit var msgBox: EditText
    private lateinit var keyBox: EditText
    private lateinit var contactBox: EditText
    private lateinit var sendBtn: TextView
    private lateinit var note: TextView
    private lateinit var replyCard: LinearLayout
    private lateinit var replyHead: TextView
    private lateinit var replyText: TextView
    private var busy = false

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun shape(fill: Int, radius: Int, stroke: Int = 0) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = radius * resources.displayMetrics.density
        if (stroke != 0) setStroke(px(1), stroke)
    }

    private fun label(t: String, size: Float, color: Int, bold: Boolean = false, center: Boolean = false) =
        TextView(this).apply {
            text = t; textSize = size; setTextColor(color)
            gravity = if (center) Gravity.CENTER else Gravity.START
            if (bold) setTypeface(typeface, Typeface.BOLD)
        }

    private fun field(hintText: String, multi: Boolean) = EditText(this).apply {
        hint = hintText
        setTextColor(cText)
        setHintTextColor(Color.parseColor("#667085"))
        textSize = 15f
        background = shape(Color.parseColor("#0F1218"), 14, cLine)
        setPadding(px(14), px(12), px(14), px(12))
        if (multi) {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            minLines = 3
            gravity = Gravity.TOP
        } else {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            isSingleLine = true
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = cBg
        window.navigationBarColor = cBg

        cat = when (License.lastReason(this)?.first) {
            "devices" -> "device"
            "revoked", "expired" -> "renew"
            else -> "key"
        }

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(20), px(36), px(20), px(28))
        }
        val scroll = ScrollView(this).apply {
            setBackgroundColor(cBg)
            isFillViewport = true
            addView(col, LinearLayout.LayoutParams(-1, -2))
        }

        col.addView(label("Contact support", 24f, cText, true))
        col.addView(label("Tell us what is wrong. We read every message and reply on this page.", 14f, cMuted).apply {
            setPadding(0, px(6), 0, px(14))
        })

        // reply from the admin (hidden until there is something to show)
        replyCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(Color.parseColor("#12301F"), 16, Color.parseColor("#1F5B3A"))
            setPadding(px(16), px(14), px(16), px(14))
            visibility = View.GONE
        }
        replyHead = label("", 13f, Color.parseColor("#4ADE80"), true)
        replyText = label("", 15f, cText).apply { setPadding(0, px(6), 0, 0) }
        replyCard.addView(replyHead)
        replyCard.addView(replyText)
        col.addView(replyCard, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })

        // what is the problem?
        col.addView(label("What is the problem?", 13f, cMuted, true))
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        for ((code, text) in Support.CATS) {
            val tv = label(text, 15f, cText).apply {
                setPadding(px(14), px(13), px(14), px(13))
                setOnClickListener { pick(code) }
            }
            chips.add(code to tv)
            list.addView(tv, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })
        }
        col.addView(list)

        note = label("", 12f, cMuted).apply { setPadding(px(2), px(10), px(2), px(10)) }
        col.addView(note)

        keyBox = field("License key (if you have it)", false).apply {
            setText(License.savedKey(this@SupportActivity))
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        }
        col.addView(keyBox, LinearLayout.LayoutParams(-1, -2))

        msgBox = field("", true)
        col.addView(msgBox, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })

        contactBox = field("WhatsApp number (optional)", false).apply {
            setText(Support.savedContact(this@SupportActivity))
            inputType = InputType.TYPE_CLASS_PHONE
        }
        col.addView(contactBox, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })

        sendBtn = label("Send to support", 15f, Color.WHITE, true, true).apply {
            background = shape(cBlue, 14)
            setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { send() }
        }
        col.addView(sendBtn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })

        col.addView(label("Back", 14f, cMuted, true, true).apply {
            setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { finish() }
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(4) })

        setContentView(scroll)
        pick(cat)

        // is there an answer to an earlier request?
        val c = applicationContext
        thread {
            val t = Support.status(c)
            runOnUiThread {
                if (t != null && !isFinishing) {
                    val rep = t.optString("reply")
                    if (rep.isNotEmpty()) {
                        showReply("Reply from support", rep)
                        Support.markSeen(c, t.optString("id"))
                    } else if (t.optString("status") == "open") {
                        showReply("Waiting for reply", "Your last request is open. Support will answer here.")
                    }
                }
            }
        }
    }

    private fun pick(code: String) {
        cat = code
        for ((c, tv) in chips) {
            val on = c == code
            tv.background = shape(if (on) Color.parseColor("#1A2A4D") else cCard, 14, if (on) cBlue else cLine)
        }
        if (code == "device") {
            msgBox.hint = "Anything to add? (optional)"
            note.text = "Your new Device ID, key and phone model are sent automatically. Nothing to copy."
        } else {
            msgBox.hint = "Describe the problem"
            note.text = "Your key, Device ID, phone model and the last error are sent automatically."
        }
    }

    private fun showReply(head: String, body: String) {
        replyHead.text = head
        replyText.text = body
        replyCard.visibility = View.VISIBLE
    }

    private fun send() {
        if (busy) return
        val msg = msgBox.text.toString().trim()
        if (msg.isEmpty() && cat != "device") {
            Toast.makeText(this, "Please write a short message", Toast.LENGTH_SHORT).show()
            return
        }
        busy = true
        sendBtn.text = "Sending..."
        val raw = keyBox.text.toString()
        val key = License.extractKey(raw) ?: raw.trim()
        val contact = contactBox.text.toString().trim()
        val category = cat
        val c = applicationContext
        thread {
            val r = Support.send(c, category, key, msg, contact)
            runOnUiThread {
                busy = false
                sendBtn.text = "Send to support"
                if (r == null) {
                    Toast.makeText(this, "No connection. Check your internet and try again.", Toast.LENGTH_LONG).show()
                } else if (r.optBoolean("ok")) {
                    Support.saveContact(c, contact)
                    msgBox.setText("")
                    showReply("Sent", "Support got your message. Open this page again later to read the reply.")
                } else {
                    Toast.makeText(this, r.optString("error", "Could not send"), Toast.LENGTH_LONG).show()
                }
            }
        }
    }
}
