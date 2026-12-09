package com.shamar.videosaver

import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import kotlin.concurrent.thread

/** One chat thread of the owner's own linked WhatsApp: read the messages and reply. */
class ChatThreadActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#0B141A")
    private val cText = Color.parseColor("#E9EDEF")
    private val cSub = Color.parseColor("#8696A0")
    private val cWa = Color.parseColor("#25D366")
    private val cIn = Color.parseColor("#1F2C34")
    private val cOut = Color.parseColor("#005C4B")
    private val cBar = Color.parseColor("#1F2C34")

    private lateinit var jid: String
    private lateinit var msgsBox: LinearLayout
    private lateinit var scroll: ScrollView
    private lateinit var input: EditText
    private val h = Handler(Looper.getMainLooper())
    private val dp get() = resources.displayMetrics.density
    private fun px(v: Int) = (v * dp).toInt()
    private var lastCount = 0
    private var busy = false

    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        jid = intent.getStringExtra("jid") ?: ""
        val name = intent.getStringExtra("name") ?: "Chat"
        if (jid.isEmpty()) { finish(); return }

        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(cBg) }

        // header
        root.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(cBar)
            setPadding(px(6), px(10), px(14), px(10))
            addView(ImageView(this@ChatThreadActivity).apply {
                setImageResource(R.drawable.ic_back); setColorFilter(cText)
                setPadding(px(8), px(8), px(8), px(8)); setOnClickListener { finish() }
            }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(FrameLayout(this@ChatThreadActivity).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cWa) }
                addView(TextView(this@ChatThreadActivity).apply {
                    text = name.firstOrNull { it.isLetterOrDigit() }?.uppercase() ?: "+"
                    setTextColor(Color.WHITE); textSize = 16f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
                }, FrameLayout.LayoutParams(-1, -1))
                clipToOutline = true
                outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
                val pic = intent.getStringExtra("pic") ?: ""
                if (pic.isNotEmpty()) addView(ImageView(this@ChatThreadActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    Avatars.load(pic, this)
                }, FrameLayout.LayoutParams(-1, -1))
            }, LinearLayout.LayoutParams(px(38), px(38)))
            addView(TextView(this@ChatThreadActivity).apply {
                text = name; textSize = 17f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(10), 0, 0, 0); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
            }, LinearLayout.LayoutParams(0, -2, 1f))
        })

        // messages
        msgsBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(10), px(10), px(10), px(10)) }
        scroll = ScrollView(this).apply { isFillViewport = true; addView(msgsBox, FrameLayout.LayoutParams(-1, -2)) }
        root.addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))

        // input bar
        root.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.BOTTOM
            setBackgroundColor(cBg)
            setPadding(px(8), px(6), px(8), px(8))
            input = EditText(this@ChatThreadActivity).apply {
                hint = "Message"; setHintTextColor(cSub); setTextColor(cText); textSize = 15f
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                maxLines = 4
                background = GradientDrawable().apply { setColor(cBar); cornerRadius = px(22).toFloat() }
                setPadding(px(16), px(10), px(16), px(10))
            }
            addView(input, LinearLayout.LayoutParams(0, -2, 1f))
            addView(FrameLayout(this@ChatThreadActivity).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cWa) }
                addView(ImageView(this@ChatThreadActivity).apply { setImageResource(R.drawable.ic_send); setColorFilter(Color.WHITE) },
                    FrameLayout.LayoutParams(px(22), px(22), Gravity.CENTER))
                setOnClickListener { send() }
            }, LinearLayout.LayoutParams(px(46), px(46)).apply { leftMargin = px(8) })
        })

        setContentView(root)
    }

    override fun onResume() { super.onResume(); load(true); h.postDelayed(tick, 5000) }
    override fun onPause() { super.onPause(); h.removeCallbacks(tick) }
    private val tick = object : Runnable { override fun run() { load(false); h.postDelayed(this, 5000) } }

    private fun load(markRead: Boolean) {
        thread {
            var arr: org.json.JSONArray? = null
            try {
                val r = Bot.chat(this, jid, markRead)
                if (r.ok) arr = r.json.optJSONArray("msgs")
            } catch (e: Exception) {}
            if (arr != null) h.post { render(arr) }
        }
    }

    private fun render(arr: org.json.JSONArray) {
        val atBottom = !scroll.canScrollVertically(1)
        val newCount = arr.length()
        msgsBox.removeAllViews()
        for (i in 0 until arr.length()) {
            val m = arr.optJSONObject(i) ?: continue
            val who = m.optString("who")
            val body = m.optString("text")
            msgsBox.addView(bubble(if (who.isNotEmpty()) "~ $who\n$body" else body, m.optBoolean("fromMe"), m.optLong("at")))
        }
        if (atBottom || newCount != lastCount) h.post { scroll.fullScroll(View.FOCUS_DOWN) }
        lastCount = newCount
    }

    private fun bubble(text: String, fromMe: Boolean, at: Long): View {
        val wrap = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = if (fromMe) Gravity.END else Gravity.START
            setPadding(0, px(2), 0, px(2))
        }
        val bub = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply { setColor(if (fromMe) cOut else cIn); cornerRadius = px(10).toFloat() }
            setPadding(px(10), px(6), px(10), px(6))
            addView(TextView(this@ChatThreadActivity).apply { this.text = text; textSize = 15f; setTextColor(cText) })
            addView(TextView(this@ChatThreadActivity).apply {
                this.text = if (at > 0) DateUtils.formatDateTime(this@ChatThreadActivity, at, DateUtils.FORMAT_SHOW_TIME) else ""
                textSize = 10f; setTextColor(cSub); gravity = Gravity.END; setPadding(px(10), px(2), 0, 0)
            })
        }
        val lp = LinearLayout.LayoutParams(-2, -2)
        lp.leftMargin = if (fromMe) px(50) else 0
        lp.rightMargin = if (fromMe) 0 else px(50)
        bub.layoutParams = lp
        wrap.addView(bub)
        return wrap
    }

    private fun send() {
        val text = input.text.toString().trim()
        if (text.isEmpty() || busy) return
        busy = true
        input.setText("")
        // optimistic bubble
        msgsBox.addView(bubble(text, true, System.currentTimeMillis()))
        h.post { scroll.fullScroll(View.FOCUS_DOWN) }
        thread {
            var arr: org.json.JSONArray? = null
            var err: String? = null
            try {
                val r = Bot.sendChat(this, jid, text)
                if (r.ok) arr = r.json.optJSONArray("msgs") else err = r.message("Couldn't send")
            } catch (e: Exception) { err = "No connection" }
            h.post {
                busy = false
                if (arr != null) render(arr)
                else { Toast.makeText(this, err ?: "Couldn't send", Toast.LENGTH_SHORT).show(); input.setText(text) }
            }
        }
    }
}
