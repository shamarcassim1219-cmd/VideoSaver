package com.shamar.videosaver

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import kotlin.concurrent.thread

/**
 * Settings → Bots → WhatsApp Bot → Chats.
 * Shows the chats of the WhatsApp the OWNER linked to their own bot (verified by their own number + token),
 * so each person sees only their own account's chats. Read-only list here; tap a chat to read / reply.
 */
class ChatsActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#000000")
    private val cCard = Color.parseColor("#1C1C1E")
    private val cText = Color.parseColor("#FFFFFF")
    private val cSub = Color.parseColor("#8E8E93")
    private val cWa = Color.parseColor("#25D366")
    private val cLine = Color.parseColor("#2C2C2E")

    private lateinit var list: LinearLayout
    private lateinit var spinner: ProgressBar
    private lateinit var empty: TextView
    private val h = Handler(Looper.getMainLooper())
    private val dp get() = resources.displayMetrics.density
    private fun px(v: Int) = (v * dp).toInt()
    private var loading = false

    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(cBg) }

        // header
        root.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(8), px(12), px(14), px(12))
            addView(ImageView(this@ChatsActivity).apply {
                setImageResource(R.drawable.ic_back); setColorFilter(cText)
                setPadding(px(8), px(8), px(8), px(8))
                setOnClickListener { finish() }
            }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(TextView(this@ChatsActivity).apply {
                text = "Chats"; textSize = 20f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(6), 0, 0, 0)
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(ImageView(this@ChatsActivity).apply {
                setImageResource(R.drawable.ic_reload); setColorFilter(cWa)
                setPadding(px(8), px(8), px(8), px(8))
                setOnClickListener { load() }
            }, LinearLayout.LayoutParams(px(40), px(40)))
        })
        root.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1))

        spinner = ProgressBar(this).apply { visibility = View.GONE }
        empty = TextView(this).apply {
            text = "No chats yet.\nWhen someone messages your WhatsApp, it shows up here."
            textSize = 14f; setTextColor(cSub); gravity = Gravity.CENTER
            setPadding(px(30), px(60), px(30), px(30)); visibility = View.GONE
        }
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        root.addView(spinner, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(40); gravity = Gravity.CENTER_HORIZONTAL })
        root.addView(ScrollView(this).apply {
            isFillViewport = true
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(empty); addView(list)
            }, FrameLayout.LayoutParams(-1, -2))
        }, LinearLayout.LayoutParams(-1, 0, 1f))

        setContentView(root)
    }

    override fun onResume() { super.onResume(); load(); h.postDelayed(tick, 8000) }
    override fun onPause() { super.onPause(); h.removeCallbacks(tick) }
    private val tick = object : Runnable { override fun run() { load(); h.postDelayed(this, 8000) } }

    private fun load() {
        if (loading) return
        loading = true
        if (list.childCount == 0) spinner.visibility = View.VISIBLE
        thread {
            var err: String? = null
            var chats: org.json.JSONArray? = null
            try {
                val r = Bot.chats(this)
                if (r.ok) chats = r.json.optJSONArray("chats") else err = r.message("Couldn't load chats")
            } catch (e: Exception) { err = "No connection" }
            h.post {
                loading = false
                spinner.visibility = View.GONE
                render(chats, err)
            }
        }
    }

    private fun render(chats: org.json.JSONArray?, err: String?) {
        list.removeAllViews()
        if (chats == null) {
            empty.visibility = View.VISIBLE
            empty.text = err ?: "Couldn't load chats"
            return
        }
        if (chats.length() == 0) {
            empty.visibility = View.VISIBLE
            empty.text = "No chats yet.\nWhen someone messages your WhatsApp, it shows up here."
            return
        }
        empty.visibility = View.GONE
        for (i in 0 until chats.length()) {
            val c = chats.optJSONObject(i) ?: continue
            list.addView(chatRow(c))
            if (i < chats.length() - 1)
                list.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(74) })
        }
    }

    private fun chatRow(c: org.json.JSONObject): View {
        val name = c.optString("name")
        val last = c.optString("last")
        val at = c.optLong("at")
        val unread = c.optInt("unread")
        val group = c.optBoolean("group")
        val jid = c.optString("jid")
        val fromMe = c.optBoolean("fromMe")
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(12), px(14), px(12))
            isClickable = true; isFocusable = true
            // avatar circle with initial
            addView(FrameLayout(this@ChatsActivity).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(if (group) Color.parseColor("#3A3A3C") else cWa) }
                addView(TextView(this@ChatsActivity).apply {
                    text = if (group) "#" else name.firstOrNull { it.isLetterOrDigit() }?.uppercase() ?: "+"
                    setTextColor(Color.WHITE); textSize = 18f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
                }, FrameLayout.LayoutParams(-1, -1))
            }, LinearLayout.LayoutParams(px(46), px(46)))
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, px(8), 0)
                addView(TextView(this@ChatsActivity).apply {
                    text = name; textSize = 16f; setTextColor(cText)
                    if (unread > 0) setTypeface(typeface, Typeface.BOLD)
                    maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                })
                addView(TextView(this@ChatsActivity).apply {
                    text = (if (fromMe) "You: " else "") + last
                    textSize = 13f; setTextColor(if (unread > 0) cText else cSub)
                    maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                    setPadding(0, px(2), 0, 0)
                })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.END
                addView(TextView(this@ChatsActivity).apply {
                    text = if (at > 0) DateUtils.getRelativeTimeSpanString(at, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS).toString() else ""
                    textSize = 11f; setTextColor(if (unread > 0) cWa else cSub)
                })
                if (unread > 0) addView(TextView(this@ChatsActivity).apply {
                    text = if (unread > 99) "99+" else unread.toString()
                    setTextColor(Color.WHITE); textSize = 11f; setTypeface(typeface, Typeface.BOLD)
                    gravity = Gravity.CENTER
                    background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cWa) }
                    val s = px(20); minWidth = s; minHeight = s
                    setPadding(px(6), px(2), px(6), px(2))
                }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(4); gravity = Gravity.END })
            }, LinearLayout.LayoutParams(-2, -2))
            setOnClickListener {
                startActivity(Intent(this@ChatsActivity, ChatThreadActivity::class.java)
                    .putExtra("jid", jid).putExtra("name", name))
            }
        }
    }
}
