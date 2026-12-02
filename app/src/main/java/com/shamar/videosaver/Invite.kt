package com.shamar.videosaver

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * Invite friends: 1 invited friend = one 1-day key, kept in a "key store" on the server (max 5 waiting keys).
 * When the current key ends and the app locks, a stored key is used automatically (see LicenseActivity).
 */
object Invite {
    class Key(val key: String, val status: String, val expires: Long)          // status: unused / active / expired
    class Person(val name: String, val at: Long, val rewarded: Boolean)
    class Info(
        val code: String, val total: Int, val pending: Int, val max: Int,
        val keys: List<Key>, val people: List<Person>, val invitedBy: Boolean, val shareUrl: String,
    ) { val waiting get() = keys.count { it.status == "unused" } }

    /** Background thread only. Returns null when the server cannot be reached. */
    private fun post(c: Context, path: String, extra: JSONObject = JSONObject()): JSONObject? = try {
        val conn = URL(License.SERVER + path).openConnection() as HttpURLConnection
        conn.requestMethod = "POST"
        conn.connectTimeout = 12_000
        conn.readTimeout = 12_000
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/json")
        val name = listOf(Build.MANUFACTURER, Build.MODEL).map { it.trim() }.filter { it.isNotEmpty() }
            .distinct().joinToString(" ").take(80)
        extra.put("device", License.deviceId(c)).put("device_name", name)
        conn.outputStream.use { it.write(extra.toString().toByteArray()) }
        val http = conn.responseCode
        val text = (if (http in 200..299) conn.inputStream else conn.errorStream)
            ?.bufferedReader()?.use { it.readText() } ?: ""
        JSONObject(text)
    } catch (e: Exception) { null }

    fun status(c: Context): Info? {
        val r = post(c, "/api/invite/status") ?: return null
        if (!r.optBoolean("ok")) return null
        val keys = ArrayList<Key>()
        r.optJSONArray("keys")?.let { a ->
            for (i in 0 until a.length()) {
                val o = a.optJSONObject(i) ?: continue
                keys.add(Key(o.optString("key"), o.optString("status"), o.optLong("expires")))
            }
        }
        val people = ArrayList<Person>()
        r.optJSONArray("invited")?.let { a ->
            for (i in 0 until a.length()) {
                val o = a.optJSONObject(i) ?: continue
                people.add(Person(o.optString("name"), o.optLong("at"), o.optBoolean("rewarded")))
            }
        }
        return Info(
            code = r.optString("code"), total = r.optInt("total"), pending = r.optInt("pending"),
            max = r.optInt("store_max", 5), keys = keys, people = people,
            invitedBy = r.optBoolean("invited_by"), shareUrl = r.optString("share_url"),
        )
    }

    /** Returns (ok, message). */
    fun apply(c: Context, code: String): Pair<Boolean, String> {
        val r = post(c, "/api/invite/apply", JSONObject().put("code", code))
            ?: return Pair(false, "Cannot reach the server. Check your internet.")
        return if (r.optBoolean("ok")) Pair(true, r.optString("message", "Invite accepted."))
        else Pair(false, r.optString("error").ifEmpty { "Could not use this code." })
    }
}

class InviteActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#F4F1EA")
    private val cCard = Color.parseColor("#FFFFFF")
    private val cLine = Color.parseColor("#E4E0D6")
    private val cText = Color.parseColor("#16231E")
    private val cMuted = Color.parseColor("#6B756F")
    private val cAcc = Color.parseColor("#0F9D6E")
    private val cAcc2 = Color.parseColor("#12B886")
    private val cWarn = Color.parseColor("#A86A12")
    private val cBad = Color.parseColor("#C0392B")

    private lateinit var content: LinearLayout
    private var busy = false

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun shape(fill: Int, radius: Int, stroke: Int = 0) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = radius * resources.displayMetrics.density
        if (stroke != 0) setStroke(px(1), stroke)
    }

    private fun tv(t: String, size: Float, color: Int, bold: Boolean = false, center: Boolean = false) =
        TextView(this).apply {
            text = t; textSize = size; setTextColor(color)
            if (bold) setTypeface(typeface, Typeface.BOLD)
            if (center) gravity = Gravity.CENTER
        }

    private fun lp(w: Int, h: Int, top: Int = 0) = LinearLayout.LayoutParams(w, h).apply { topMargin = px(top) }

    private fun card() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = shape(cCard, 20, cLine)
        setPadding(px(16), px(14), px(16), px(14))
    }

    private fun chip(text: String, fg: Int) = tv(text, 11f, fg, true).apply {
        background = shape((fg and 0x00FFFFFF) or 0x22000000, 99)
        setPadding(px(10), px(4), px(10), px(4))
    }

    private fun date(ms: Long) = if (ms <= 0) "" else SimpleDateFormat("d MMM, h:mm a", Locale.getDefault()).format(Date(ms))

    private fun copy(label: String, text: String) {
        (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText(label, text))
        Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true
        }
        val back = ImageView(this).apply {
            setImageResource(R.drawable.ic_close)
            setColorFilter(cText)
            scaleType = ImageView.ScaleType.CENTER
            background = shape(cCard, 14, cLine)
            setOnClickListener { finish() }
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(16), px(12), px(16), px(8))
            addView(tv("Invite friends", 21f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
            addView(back, LinearLayout.LayoutParams(px(38), px(38)))
        }
        content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(16), px(6), px(16), px(24))
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(bar, LinearLayout.LayoutParams(-1, -2))
            addView(ScrollView(this@InviteActivity).apply { isFillViewport = true; addView(content, LinearLayout.LayoutParams(-1, -2)) },
                LinearLayout.LayoutParams(-1, 0, 1f))
        }
        setContentView(root)
        content.addView(tv("Loading...", 14f, cMuted, false, true).apply { setPadding(0, px(40), 0, 0) }, lp(-1, -2))
    }

    override fun onResume() {
        super.onResume()
        load()
    }

    private fun load() {
        val c = applicationContext
        thread {
            val i = Invite.status(c)
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                if (i == null) showError() else draw(i)
            }
        }
    }

    private fun showError() {
        content.removeAllViews()
        content.addView(tv("Cannot reach the server. Check your internet and try again.", 14f, cMuted, false, true)
            .apply { setPadding(0, px(40), 0, px(16)) }, lp(-1, -2))
        content.addView(tv("Try again", 15f, Color.WHITE, true, true).apply {
            background = shape(cAcc, 16); setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { load() }
        }, lp(-1, -2))
    }

    private fun draw(i: Invite.Info) {
        content.removeAllViews()

        // ---- hero: code + share
        val hero = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(cAcc, cAcc2))
                .apply { cornerRadius = px(24).toFloat() }
            setPadding(px(20), px(20), px(20), px(20))
        }
        hero.addView(tv("Invite a friend, get a free day", 19f, Color.WHITE, true))
        hero.addView(tv("Every friend who joins with your code adds a 1-day key to your key store.", 13f, Color.parseColor("#E6FFF4"))
            .apply { setPadding(0, px(4), 0, px(14)) })
        val codeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = shape(Color.parseColor("#33FFFFFF"), 16)
            setPadding(px(16), px(10), px(8), px(10))
        }
        val codeCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        codeCol.addView(tv("YOUR INVITE CODE", 10f, Color.parseColor("#D7F5E8"), true))
        codeCol.addView(tv(i.code.ifEmpty { "------" }, 26f, Color.WHITE, true).apply {
            typeface = Typeface.MONOSPACE; letterSpacing = 0.14f
        })
        codeRow.addView(codeCol, LinearLayout.LayoutParams(0, -2, 1f))
        codeRow.addView(tv("Copy", 14f, Color.WHITE, true).apply {
            setPadding(px(14), px(10), px(14), px(10))
            setOnClickListener { copy("Invite code", i.code) }
        })
        hero.addView(codeRow, lp(-1, -2))
        hero.addView(tv("Share invite", 16f, cAcc, true, true).apply {
            background = shape(Color.WHITE, 16); setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { share(i) }
        }, lp(-1, -2, 12))
        content.addView(hero, lp(-1, -2, 4))

        // ---- numbers
        val stats = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        fun stat(big: String, small: String) = card().apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(tv(big, 26f, cAcc, true, true))
            addView(tv(small, 12f, cMuted, false, true))
        }
        stats.addView(stat(i.total.toString(), "Friends invited"), LinearLayout.LayoutParams(0, -2, 1f))
        stats.addView(stat("${i.waiting} / ${i.max}", "Keys in store"), LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(10) })
        content.addView(stats, lp(-1, -2, 14))

        // ---- key store
        val store = card()
        store.addView(tv("Key store", 16f, cText, true))
        store.addView(tv("When your key ends, Vidro uses a key from here automatically. The store keeps up to ${i.max} keys.", 12f, cMuted)
            .apply { setPadding(0, px(2), 0, px(8)) })
        val order = mapOf("unused" to 0, "active" to 1, "expired" to 2)
        val shown = i.keys.sortedBy { order[it.status] ?: 3 }.take(8)
        if (shown.isEmpty()) {
            store.addView(tv("No keys yet. Invite a friend to earn one.", 13f, cMuted).apply { setPadding(0, px(6), 0, px(4)) })
        }
        shown.forEach { k ->
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = shape(Color.parseColor("#F7F5EF"), 14)
                setPadding(px(12), px(10), px(10), px(10))
                setOnClickListener { copy("Key", k.key) }
            }
            val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            col.addView(tv(k.key, 13f, cText, true).apply { typeface = Typeface.MONOSPACE })
            col.addView(tv(
                when (k.status) { "unused" -> "1 day · starts when you use it"; "active" -> "In use · ends " + date(k.expires); else -> "Ended " + date(k.expires) },
                11f, cMuted))
            row.addView(col, LinearLayout.LayoutParams(0, -2, 1f))
            if (k.status == "unused") {
                row.addView(tv("Use", 13f, Color.WHITE, true, true).apply {
                    background = shape(cAcc, 12); setPadding(px(16), px(8), px(16), px(8))
                    setOnClickListener { useKey(k.key) }
                })
            } else {
                row.addView(chip(if (k.status == "active") "ACTIVE" else "ENDED", if (k.status == "active") cAcc else cMuted))
            }
            store.addView(row, lp(-1, -2, 8))
        }
        if (i.pending > 0) {
            store.addView(tv("${i.pending} invite(s) are waiting for space in the store. They are added when you use a key.", 12f, cWarn, true)
                .apply { setPadding(0, px(10), 0, 0) })
        }
        content.addView(store, lp(-1, -2, 14))

        // ---- people invited
        val ppl = card()
        ppl.addView(tv("People you invited (${i.total})", 16f, cText, true))
        if (i.people.isEmpty()) {
            ppl.addView(tv("Nobody yet. Share your code with friends.", 13f, cMuted).apply { setPadding(0, px(6), 0, px(2)) })
        }
        i.people.take(30).forEachIndexed { n, p ->
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, px(8), 0, px(8))
            }
            val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            col.addView(tv(p.name.ifEmpty { "Friend ${i.total - n}" }, 14f, cText, true))
            col.addView(tv(date(p.at), 11f, cMuted))
            row.addView(col, LinearLayout.LayoutParams(0, -2, 1f))
            row.addView(chip(if (p.rewarded) "KEY ADDED" else "WAITING", if (p.rewarded) cAcc else cWarn))
            ppl.addView(row, lp(-1, -2, if (n == 0) 6 else 0))
        }
        content.addView(ppl, lp(-1, -2, 14))

        // ---- "a friend invited me"
        if (!i.invitedBy) {
            val have = card()
            have.addView(tv("Did a friend invite you?", 16f, cText, true))
            have.addView(tv("Enter their code so they get their free day.", 12f, cMuted).apply { setPadding(0, px(2), 0, px(8)) })
            val input = EditText(this).apply {
                hint = "Friend's invite code"
                setTextColor(cText); setHintTextColor(Color.parseColor("#9AA39D"))
                textSize = 15f; isSingleLine = true
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
                background = shape(Color.parseColor("#F7F5EF"), 14, Color.parseColor("#D9D4C7"))
                setPadding(px(14), px(12), px(14), px(12))
            }
            have.addView(input, lp(-1, -2))
            have.addView(tv("Apply code", 15f, Color.WHITE, true, true).apply {
                background = shape(cAcc, 14); setPadding(px(14), px(13), px(14), px(13))
                setOnClickListener { applyCode(input.text.toString()) }
            }, lp(-1, -2, 10))
            content.addView(have, lp(-1, -2, 14))
        }
    }

    private fun share(i: Invite.Info) {
        val text = buildString {
            append("Vidro - video downloader\n")
            if (i.shareUrl.isNotEmpty()) append("Get the app: ").append(i.shareUrl).append("\n")
            append("Open it and enter my invite code: ").append(i.code)
        }
        try {
            startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT, text), "Share invite"))
        } catch (e: Exception) { copy("Invite", text) }
    }

    private fun applyCode(code: String) {
        if (busy) return
        if (code.isBlank()) { Toast.makeText(this, "Enter the invite code first", Toast.LENGTH_SHORT).show(); return }
        busy = true
        val c = applicationContext
        thread {
            val r = Invite.apply(c, code)
            runOnUiThread {
                busy = false
                if (isFinishing) return@runOnUiThread
                Toast.makeText(this, r.second, Toast.LENGTH_LONG).show()
                if (r.first) load()
            }
        }
    }

    private fun useKey(key: String) {
        if (busy) return
        val go = {
            busy = true
            Toast.makeText(this, "Activating...", Toast.LENGTH_SHORT).show()
            val c = applicationContext
            thread {
                val r = License.activate(c, key, false)
                runOnUiThread {
                    busy = false
                    if (isFinishing) return@runOnUiThread
                    when (r) {
                        is License.Result.Ok -> { Toast.makeText(this, "Key activated · " + License.timeLeftText(this), Toast.LENGTH_LONG).show(); load() }
                        is License.Result.Rejected -> Toast.makeText(this, r.message, Toast.LENGTH_LONG).show()
                        is License.Result.NetworkError -> Toast.makeText(this, "No connection. Check your internet.", Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
        if (License.status(this) == License.Status.OK) {
            AlertDialog.Builder(this)
                .setTitle("Use this key now?")
                .setMessage("It replaces your current key, so the time left on your current key is lost. Use it only when your key has ended.")
                .setPositiveButton("Use now") { _, _ -> go() }
                .setNegativeButton("Cancel", null)
                .show()
        } else go()
    }
}
