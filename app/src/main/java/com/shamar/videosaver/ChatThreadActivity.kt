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
    private val cRead = Color.parseColor("#53BDEB")   // blue ticks: read

    private lateinit var jid: String
    private lateinit var msgsBox: LinearLayout
    private lateinit var scroll: ScrollView
    private lateinit var input: EditText
    private val h = Handler(Looper.getMainLooper())
    private val dp get() = resources.displayMetrics.density
    private fun px(v: Int) = (v * dp).toInt()
    private var lastCount = 0
    private var busy = false
    private var statusTv: TextView? = null          // "typing…" / "recording audio…" under the name
    private var bellTv: TextView? = null            // alerts on / off for this chat
    private var watching = false
    private var ghosts = org.json.JSONArray()       // "started typing, sent nothing" moments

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
                if (jid.endsWith("@s.whatsapp.net")) addView(ImageView(this@ChatThreadActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    Avatars.loadContact(this@ChatThreadActivity, jid, this)
                }, FrameLayout.LayoutParams(-1, -1))
            }, LinearLayout.LayoutParams(px(38), px(38)))
            addView(LinearLayout(this@ChatThreadActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(TextView(this@ChatThreadActivity).apply {
                    text = name; textSize = 17f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                    setPadding(px(10), 0, 0, 0); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                })
                statusTv = TextView(this@ChatThreadActivity).apply {
                    textSize = 12f; setTextColor(cWa); setPadding(px(10), 0, 0, 0); maxLines = 1
                    visibility = View.GONE
                }
                addView(statusTv)
            }, LinearLayout.LayoutParams(0, -2, 1f))
            // bell: typing / recording / edit alerts for this chat
            if (!jid.endsWith("@g.us")) {
                bellTv = TextView(this@ChatThreadActivity).apply {
                    text = "\uD83D\uDD15"; textSize = 18f
                    setPadding(px(8), px(4), px(8), px(4))
                    setOnClickListener { toggleWatch() }
                }
                addView(bellTv, LinearLayout.LayoutParams(-2, -2))
            }
            addView(TextView(this@ChatThreadActivity).apply {
                text = "Export"; textSize = 13f; setTextColor(cWa); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(12), px(8), px(6), px(8))
                setOnClickListener { exportChat(name) }
            }, LinearLayout.LayoutParams(-2, -2))
            // tap the picture or the name: profile photo, last seen, calls and deleted messages of this contact
            if (!jid.endsWith("@g.us")) setOnClickListener {
                startActivity(android.content.Intent(this@ChatThreadActivity, ContactProfileActivity::class.java)
                    .putExtra("jid", jid).putExtra("name", name).putExtra("pic", intent.getStringExtra("pic") ?: ""))
            }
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
            attachBtn = roundBtn(R.drawable.ic_attach, cBar, 42) { if (recorder != null) stopRec(false) else pickPhoto() }
            addView(attachBtn, LinearLayout.LayoutParams(px(42), px(42)).apply { rightMargin = px(6) })
            input = EditText(this@ChatThreadActivity).apply {
                hint = "Message"; setHintTextColor(cSub); setTextColor(cText); textSize = 15f
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                maxLines = 4
                background = GradientDrawable().apply { setColor(cBar); cornerRadius = px(22).toFloat() }
                setPadding(px(16), px(10), px(16), px(10))
            }
            addView(input, LinearLayout.LayoutParams(0, -2, 1f))
            micBtn = roundBtn(R.drawable.ic_mic, cBar, 46) { if (recorder == null) startRec() else stopRec(true) }
            addView(micBtn, LinearLayout.LayoutParams(px(46), px(46)).apply { leftMargin = px(8) })
            addView(FrameLayout(this@ChatThreadActivity).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cWa) }
                addView(ImageView(this@ChatThreadActivity).apply { setImageResource(R.drawable.ic_send); setColorFilter(Color.WHITE) },
                    FrameLayout.LayoutParams(px(22), px(22), Gravity.CENTER))
                setOnClickListener { send() }
            }, LinearLayout.LayoutParams(px(46), px(46)).apply { leftMargin = px(8) })
        })

        setContentView(root)
        // ask WhatsApp to send this contact's typing / recording state
        if (!jid.endsWith("@g.us")) thread { try { Bot.watchPresence(this, jid) } catch (_: Exception) { } }
    }

    private fun updateStatus(act: org.json.JSONObject?) {
        val tv = statusTv ?: return
        val k = act?.optString("k").orEmpty()
        when (k) {
            "composing" -> { tv.text = "typing\u2026"; tv.visibility = View.VISIBLE }
            "recording" -> { tv.text = "recording audio\u2026"; tv.visibility = View.VISIBLE }
            else -> tv.visibility = View.GONE
        }
    }

    private fun updateBell() { bellTv?.text = if (watching) "\uD83D\uDD14" else "\uD83D\uDD15" }

    private fun toggleWatch() {
        val want = !watching
        thread {
            if (want) {
                // typing / recording only reach the server while "Track online / offline" is on
                val p = try { Bot.presence(this) } catch (_: Exception) { null }
                if (p != null && p.ok && p.json.has("trackOnline") && !p.json.optBoolean("trackOnline")) {
                    h.post {
                        Toast.makeText(this, "Turn on \"Track online / offline\" first. Opening Last Seen\u2026", Toast.LENGTH_LONG).show()
                        startActivity(android.content.Intent(this, LastSeenActivity::class.java))
                    }
                    return@thread
                }
            }
            val r = try { Bot.chatWatch(this, jid, want) } catch (_: Exception) { null }
            h.post {
                if (r != null && r.ok) {
                    watching = r.json.optBoolean("watch", want)
                    if (watching) { OnlineAlert.markUsed(this); OnlineAlert.registerToken(this) }
                    updateBell()
                    Toast.makeText(this, if (watching) "Alerts on: typing, recording and edits of this chat." else "Alerts off for this chat.", Toast.LENGTH_SHORT).show()
                } else Toast.makeText(this, "Could not change this. Try again.", Toast.LENGTH_SHORT).show()
            }
        }
    }

    override fun onResume() { super.onResume(); load(true); h.postDelayed(tick, 3000) }
    override fun onPause() { if (recorder != null) stopRec(false); super.onPause(); h.removeCallbacks(tick); stopPlayer() }
    private val tick = object : Runnable { override fun run() { load(false); h.postDelayed(this, 3000) } }

    private var limit = 200          // how many saved messages to show; "Show older" raises it
    private var total = 0            // how many messages the server has saved for this chat
    private var oldest = 0L          // time of the oldest saved message
    private var keepPos = false      // true after loading older messages: do not jump to the bottom
    @Volatile private var asking = false

    /** Saves this whole chat as a text file and opens the share sheet (Save to Files, Drive, WhatsApp...). */
    private fun exportChat(title: String) {
        Toast.makeText(this, "Preparing export…", Toast.LENGTH_SHORT).show()
        thread {
            try {
                val r = Bot.chat(this, jid, false, 800)
                if (!r.ok) { h.post { Toast.makeText(this, r.message("Could not load this chat."), Toast.LENGTH_LONG).show() }; return@thread }
                val arr = r.json.optJSONArray("msgs") ?: org.json.JSONArray()
                if (arr.length() == 0) { h.post { Toast.makeText(this, "Nothing to export in this chat yet.", Toast.LENGTH_LONG).show() }; return@thread }
                val name = r.json.optString("name").ifEmpty { title }
                val f = ChatExport.writeText(this, name, ChatExport.text(name, arr, r.json.optBoolean("group")))
                h.post { ChatExport.share(this, f, "text/plain") }
            } catch (e: Exception) {
                h.post { Toast.makeText(this, "Export failed. Please try again.", Toast.LENGTH_LONG).show() }
            }
        }
    }

    private fun load(markRead: Boolean) {
        thread {
            var arr: org.json.JSONArray? = null
            var tot = 0
            var old = 0L
            var act: org.json.JSONObject? = null
            var watch = false
            var gh = org.json.JSONArray()
            try {
                val r = Bot.chat(this, jid, markRead, limit)
                if (r.ok) {
                    arr = r.json.optJSONArray("msgs"); tot = r.json.optInt("total"); old = r.json.optLong("oldest")
                    act = r.json.optJSONObject("act"); watch = r.json.optBoolean("watch"); gh = r.json.optJSONArray("ghosts") ?: org.json.JSONArray()
                }
            } catch (e: Exception) {}
            if (arr != null) h.post { total = tot; oldest = old; watching = watch; ghosts = gh; updateStatus(act); updateBell(); render(arr) }
        }
    }

    private fun olderButton(t: String, onClick: () -> Unit) = TextView(this).apply {
        text = t; textSize = 13f; setTextColor(cWa); setTypeface(typeface, Typeface.BOLD)
        gravity = Gravity.CENTER
        setPadding(px(14), px(12), px(14), px(12))
        setOnClickListener { onClick() }
    }

    /** Asks your phone for older messages, up to about 2 weeks back (50 per request). Your phone must be online. */
    private fun askPhone() {
        if (asking) return
        asking = true; keepPos = true; lastJson = ""
        h.post { load(false) }
        thread {
            var before = total
            var noGrow = 0
            val stopAt = System.currentTimeMillis() - 14L * 24 * 3600_000
            try {
                for (round in 0 until 8) {
                    val r = Bot.chatOlder(this, jid)
                    if (!r.ok) { h.post { android.widget.Toast.makeText(this, r.message("Could not ask your phone"), android.widget.Toast.LENGTH_LONG).show() }; break }
                    Thread.sleep(5000)
                    val c = Bot.chat(this, jid, false, 20)
                    val tot = if (c.ok) c.json.optInt("total") else before
                    val old = if (c.ok) c.json.optLong("oldest") else 0L
                    if (tot <= before) { if (++noGrow >= 2) break } else { noGrow = 0; before = tot }
                    if (old in 1..stopAt) break
                }
            } catch (e: Exception) { }
            asking = false
            limit = 1000
            lastJson = ""
            h.post { load(false) }
        }
    }

    private var lastJson = ""
    private fun render(arr: org.json.JSONArray) {
        val key = arr.toString() + "|" + total + "|" + asking + "|" + ghosts.toString()
        if (key == lastJson) return          // nothing new: keep photos / players as they are
        lastJson = key
        val atBottom = !scroll.canScrollVertically(1)
        val newCount = arr.length()
        msgsBox.removeAllViews()
        if (total > arr.length()) {
            msgsBox.addView(olderButton("Show older messages (${total - arr.length()} more)") { limit += 300; keepPos = true; lastJson = ""; load(false) })
        } else if (arr.length() > 0) {
            val oldDate = if (oldest > 0) java.text.SimpleDateFormat("d MMM", java.util.Locale.ENGLISH).format(java.util.Date(oldest)) else ""
            msgsBox.addView(olderButton(if (asking) "Asking your phone for older messages…" else "Saved from $oldDate · Ask your phone for older messages") { askPhone() })
        }
        // "started typing but sent nothing" moments sit between the messages by time
        val firstAt = arr.optJSONObject(0)?.optLong("at") ?: 0L
        val gl = ArrayList<org.json.JSONObject>()
        for (i in 0 until ghosts.length()) ghosts.optJSONObject(i)?.let { if (it.optLong("at") >= firstAt) gl.add(it) }
        gl.sortBy { it.optLong("at") }
        var gi = 0
        for (i in 0 until arr.length()) {
            val m = arr.optJSONObject(i) ?: continue
            while (gi < gl.size && gl[gi].optLong("at") <= m.optLong("at")) msgsBox.addView(ghostView(gl[gi++]))
            msgsBox.addView(bubble(m))
        }
        while (gi < gl.size) msgsBox.addView(ghostView(gl[gi++]))
        if (keepPos) keepPos = false
        else if (atBottom || newCount != lastCount) h.post { scroll.fullScroll(View.FOCUS_DOWN) }
        lastCount = newCount
    }

    private fun ghostView(g: org.json.JSONObject): View = TextView(this).apply {
        val time = DateUtils.formatDateTime(this@ChatThreadActivity, g.optLong("at"), DateUtils.FORMAT_SHOW_TIME)
        text = if (g.optString("k") == "recording") "\uD83C\uDF99\uFE0F Started a voice message, sent nothing  \u00B7  $time"
               else "\u270D\uFE0F Typed something, sent nothing  \u00B7  $time"
        textSize = 11f; setTextColor(cSub); gravity = Gravity.CENTER
        background = GradientDrawable().apply { setColor(cBar); cornerRadius = px(10).toFloat() }
        setPadding(px(10), px(4), px(10), px(4))
        layoutParams = LinearLayout.LayoutParams(-2, -2).apply { gravity = Gravity.CENTER_HORIZONTAL; topMargin = px(4); bottomMargin = px(4) }
    }

    private fun bubble(text: String, fromMe: Boolean, at: Long): View =
        bubble(org.json.JSONObject().put("text", text).put("fromMe", fromMe).put("at", at).put("kind", "text"))

    private fun bubble(m: org.json.JSONObject): View {
        val fromMe = m.optBoolean("fromMe")
        val at = m.optLong("at")
        val kind = m.optString("kind", "text")
        val who = m.optString("who")
        val id = m.optString("id")
        val wrap = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = if (fromMe) Gravity.END else Gravity.START
            setPadding(0, px(2), 0, px(2))
        }
        val bub = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply { setColor(if (fromMe) cOut else cIn); cornerRadius = px(10).toFloat() }
            setPadding(px(if (kind == "image" || kind == "sticker") 4 else 10), px(6), px(if (kind == "image" || kind == "sticker") 4 else 10), px(6))
            if (who.isNotEmpty()) addView(TextView(this@ChatThreadActivity).apply {
                this.text = "~ $who"; textSize = 12f; setTextColor(cWa); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(4), 0, px(4), px(2))
            })
            val caption = m.optString("caption")
            if (m.optBoolean("vo")) addView(TextView(this@ChatThreadActivity).apply {
                text = "View once"; textSize = 11f; setTextColor(cWa); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(6), px(2), px(6), px(3))
            })
            when (kind) {
                "image", "sticker" -> {
                    addView(photoView(id, kind == "sticker"))
                    if (caption.isNotEmpty()) addView(textView(caption).apply { setPadding(px(6), px(4), px(6), 0) })
                }
                "audio" -> addView(voiceView(id, m.optInt("secs"), m.optBoolean("ptt")))
                "video" -> {
                    addView(mediaButton("Video" + secsText(m.optInt("secs")) + "  ·  tap to play") { openVideo(id, it) })
                    if (caption.isNotEmpty()) addView(textView(caption).apply { setPadding(0, px(4), 0, 0) })
                }
                "document" -> addView(textView("" + m.optString("file").ifEmpty { "File" }))
                else -> addView(textView(m.optString("text")))
            }
            // edited message: every earlier version stays visible
            val hist = m.optJSONArray("hist")
            if (hist != null && hist.length() > 0) {
                addView(TextView(this@ChatThreadActivity).apply {
                    text = "\u270F\uFE0F Edited"; textSize = 11f; setTextColor(cWa); setTypeface(typeface, Typeface.BOLD)
                    setPadding(px(4), px(6), px(4), px(2))
                })
                for (hi in hist.length() - 1 downTo 0) {
                    val e = hist.optJSONObject(hi) ?: continue
                    val et = DateUtils.formatDateTime(this@ChatThreadActivity, e.optLong("at"), DateUtils.FORMAT_SHOW_TIME)
                    addView(TextView(this@ChatThreadActivity).apply {
                        text = "Before: " + e.optString("text") + "  ($et)"; textSize = 12f; setTextColor(cSub)
                        setTypeface(typeface, Typeface.ITALIC)
                        setPadding(px(8), px(2), px(4), px(2))
                    })
                }
            }
            addView(TextView(this@ChatThreadActivity).apply {
                val time = if (at > 0) DateUtils.formatDateTime(this@ChatThreadActivity, at, DateUtils.FORMAT_SHOW_TIME) else ""
                // delivery state of our own messages: 2 sent, 3 delivered, 4 read (blue)
                val st = if (fromMe) m.optInt("st", 0) else 0
                if (st >= 2) {
                    val tick = if (st >= 3) "\u2713\u2713" else "\u2713"
                    val sp = android.text.SpannableString("$time  $tick")
                    sp.setSpan(android.text.style.ForegroundColorSpan(if (st >= 4) cRead else cSub), time.length + 2, sp.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    sp.setSpan(android.text.style.StyleSpan(Typeface.BOLD), time.length + 2, sp.length, android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    this.text = sp
                } else this.text = time
                textSize = 10f; setTextColor(cSub); gravity = Gravity.END; setPadding(px(10), px(2), px(4), 0)
            }, LinearLayout.LayoutParams(-1, -2))
        }
        val lp = LinearLayout.LayoutParams(-2, -2)
        lp.leftMargin = if (fromMe) px(50) else 0
        lp.rightMargin = if (fromMe) 0 else px(50)
        bub.layoutParams = lp
        wrap.addView(bub)
        return wrap
    }

    private fun textView(t: String) = TextView(this).apply { text = t; textSize = 15f; setTextColor(cText) }
    private fun secsText(s: Int) = if (s > 0) "  %d:%02d".format(s / 60, s % 60) else ""

    // ================= media =================
    private val mediaDir by lazy { java.io.File(cacheDir, "chat-media").apply { mkdirs() } }
    private val photoCache = android.util.LruCache<String, android.graphics.Bitmap>(40)
    private val pool = java.util.concurrent.Executors.newFixedThreadPool(2)

    /** Downloads once into the cache folder, then reuses the file. */
    private fun fetch(id: String, ext: String, done: (java.io.File?) -> Unit) {
        val f = java.io.File(mediaDir, id.filter { it.isLetterOrDigit() } + "." + ext)
        if (f.exists() && f.length() > 0) { done(f); return }
        pool.execute {
            val bytes = try { Bot.media(this, id) } catch (e: Exception) { null }
            if (bytes != null && bytes.isNotEmpty()) f.writeBytes(bytes)
            h.post { if (!isFinishing) done(if (f.exists() && f.length() > 0) f else null) }
        }
    }

    private fun photoView(id: String, sticker: Boolean): View {
        val size = if (sticker) px(140) else px(230)
        val iv = ImageView(this).apply {
            scaleType = if (sticker) ImageView.ScaleType.FIT_CENTER else ImageView.ScaleType.CENTER_CROP
            background = GradientDrawable().apply { setColor(if (sticker) Color.TRANSPARENT else Color.parseColor("#11000000")); cornerRadius = px(8).toFloat() }
            clipToOutline = true
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
        }
        val label = TextView(this).apply { text = if (sticker) "" else "Loading…"; textSize = 13f; setTextColor(cSub); gravity = Gravity.CENTER }
        val box = FrameLayout(this).apply {
            addView(label, FrameLayout.LayoutParams(-1, -1))
            addView(iv, FrameLayout.LayoutParams(-1, -1))
            layoutParams = LinearLayout.LayoutParams(size, if (sticker) size else px(230))
        }
        val cached = photoCache.get(id)
        if (cached != null) { iv.setImageBitmap(cached); label.visibility = View.GONE }
        else fetch(id, if (sticker) "webp" else "jpg") { f ->
            if (f == null) { label.text = if (sticker) "Sticker" else "Photo\n(no longer available)"; return@fetch }
            pool.execute {
                val bmp = decode(f, 700)
                h.post {
                    if (bmp == null) { label.text = "Photo"; return@post }
                    photoCache.put(id, bmp); iv.setImageBitmap(bmp); label.visibility = View.GONE
                }
            }
        }
        if (!sticker) box.setOnClickListener {
            fetch(id, "jpg") { f -> if (f != null) showPhoto(f) else Toast.makeText(this, "Photo is no longer available", Toast.LENGTH_SHORT).show() }
        }
        return box
    }

    private fun decode(f: java.io.File, max: Int): android.graphics.Bitmap? = try {
        val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeFile(f.absolutePath, o)
        var sample = 1
        while (maxOf(o.outWidth, o.outHeight) / (sample * 2) >= max) sample *= 2
        android.graphics.BitmapFactory.decodeFile(f.absolutePath, android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (e: Exception) { null }

    /** Full screen photo, tap to close. */
    private fun showPhoto(f: java.io.File) {
        val d = android.app.Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val iv = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER; setBackgroundColor(Color.BLACK)
            setOnClickListener { d.dismiss() }
        }
        d.setContentView(iv)
        d.show()
        pool.execute { val b = decode(f, 2000); h.post { if (b != null) iv.setImageBitmap(b) } }
    }

    private fun mediaButton(t: String, onClick: (TextView) -> Unit) = TextView(this).apply {
        text = t; textSize = 14f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
        setPadding(px(4), px(6), px(4), px(6))
        setOnClickListener { onClick(this) }
    }

    // ---- voice / audio ----
    private var player: android.media.MediaPlayer? = null
    private var playingBtn: TextView? = null
    private var playingLabel = ""

    private fun voiceView(id: String, secs: Int, ptt: Boolean): View {
        val label = (if (ptt) "Voice" else "Audio") + secsText(secs)
        return mediaButton("▶   $label") { btn ->
            if (playingBtn === btn) { stopPlayer(); return@mediaButton }
            stopPlayer()
            btn.text = "$label"
            fetch(id, "ogg") { f ->
                if (f == null) { btn.text = "▶   $label"; Toast.makeText(this, "Voice is no longer available", Toast.LENGTH_SHORT).show(); return@fetch }
                try {
                    player = android.media.MediaPlayer().apply {
                        setDataSource(f.absolutePath)
                        setOnCompletionListener { stopPlayer() }
                        prepare(); start()
                    }
                    playingBtn = btn; playingLabel = label
                    btn.text = "$label"
                } catch (e: Exception) { btn.text = "▶   $label"; stopPlayer(); Toast.makeText(this, "Can't play this voice", Toast.LENGTH_SHORT).show() }
            }
        }
    }

    private fun stopPlayer() {
        try { player?.stop() } catch (e: Exception) {}
        try { player?.release() } catch (e: Exception) {}
        player = null
        playingBtn?.text = "▶   $playingLabel"
        playingBtn = null
    }

    // ---- video ----
    private fun openVideo(id: String, btn: TextView) {
        val old = btn.text
        btn.text = "Loading video…"
        fetch(id, "mp4") { f ->
            btn.text = old
            if (f == null) { Toast.makeText(this, "Video is no longer available or too big", Toast.LENGTH_SHORT).show(); return@fetch }
            stopPlayer()
            val d = android.app.Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
            val vv = android.widget.VideoView(this)
            val box = FrameLayout(this).apply {
                setBackgroundColor(Color.BLACK)
                addView(vv, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))
            }
            vv.setMediaController(android.widget.MediaController(this).apply { setAnchorView(vv) })
            vv.setVideoPath(f.absolutePath)
            vv.setOnPreparedListener { vv.start() }
            d.setContentView(box)
            d.setOnDismissListener { vv.stopPlayback() }
            d.show()
        }
    }

    override fun onDestroy() { if (recorder != null) stopRec(false); stopPlayer(); pool.shutdownNow(); super.onDestroy() }

    // ================= photo + voice =================
    private val REQ_PHOTO = 72
    private val REQ_MIC = 73
    private var recorder: android.media.MediaRecorder? = null
    private var recFile: java.io.File? = null
    private var recStart = 0L
    private lateinit var attachBtn: FrameLayout
    private lateinit var micBtn: FrameLayout

    private fun roundBtn(icon: Int, color: Int, size: Int, onClick: () -> Unit) = FrameLayout(this).apply {
        background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(color) }
        addView(ImageView(this@ChatThreadActivity).apply { setImageResource(icon); setColorFilter(Color.WHITE) },
            FrameLayout.LayoutParams(px(22), px(22), Gravity.CENTER))
        setOnClickListener { onClick() }
        minimumWidth = px(size); minimumHeight = px(size)
    }

    private fun setRecUi(on: Boolean) {
        (micBtn.background as GradientDrawable).setColor(if (on) Color.parseColor("#E5484D") else cBar)
        (attachBtn.getChildAt(0) as ImageView).setImageResource(if (on) R.drawable.ic_close else R.drawable.ic_attach)
        input.isEnabled = !on
        if (!on) input.hint = "Message"
    }

    @Suppress("DEPRECATION")
    private fun pickPhoto() {
        if (busy) return
        try {
            startActivityForResult(android.content.Intent(android.content.Intent.ACTION_GET_CONTENT)
                .setType("image/*").addCategory(android.content.Intent.CATEGORY_OPENABLE), REQ_PHOTO)
        } catch (e: Exception) { Toast.makeText(this, "No photo picker found", Toast.LENGTH_SHORT).show() }
    }

    @Deprecated("simple picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PHOTO && resultCode == RESULT_OK) data?.data?.let { sendPhoto(it) }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_MIC) {
            if (grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED) startRec()
            else Toast.makeText(this, "Allow the microphone to send a voice message", Toast.LENGTH_SHORT).show()
        }
    }

    /** The photo shrunk to 1600 px, upright, as JPEG. */
    private fun shrink(uri: android.net.Uri): ByteArray? {
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { android.graphics.BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= 1600) sample *= 2
        var bmp = contentResolver.openInputStream(uri)?.use {
            android.graphics.BitmapFactory.decodeStream(it, null, android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return null
        val orient = try {
            contentResolver.openInputStream(uri)?.use { android.media.ExifInterface(it).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1) } ?: 1
        } catch (e: Exception) { 1 }
        val deg = when (orient) { 6 -> 90f; 3 -> 180f; 8 -> 270f; else -> 0f }
        if (deg != 0f) bmp = android.graphics.Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, android.graphics.Matrix().apply { postRotate(deg) }, true)
        val bos = java.io.ByteArrayOutputStream()
        bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, bos)
        return bos.toByteArray()
    }

    private fun sendPhoto(uri: android.net.Uri) {
        if (busy) return
        val caption = input.text.toString().trim()
        busy = true
        if (caption.isNotEmpty()) input.setText("")
        msgsBox.addView(bubble("Sending photo...", true, System.currentTimeMillis()))
        h.post { scroll.fullScroll(View.FOCUS_DOWN) }
        thread {
            val bytes = try { shrink(uri) } catch (e: Exception) { null }
            if (bytes == null) {
                h.post { busy = false; dropLastBubble(); Toast.makeText(this, "Can't read this photo", Toast.LENGTH_SHORT).show() }
                return@thread
            }
            postMedia("image", bytes, caption, 0)
        }
    }

    private fun dropLastBubble() { if (msgsBox.childCount > 0) msgsBox.removeViewAt(msgsBox.childCount - 1) }

    private fun postMedia(kind: String, bytes: ByteArray, caption: String, secs: Int) {
        var arr: org.json.JSONArray? = null
        var err: String? = null
        try {
            val r = Bot.sendChatMedia(this, jid, kind, bytes, caption, secs)
            if (r.ok) arr = r.json.optJSONArray("msgs") else err = r.message("Couldn't send")
        } catch (e: Exception) { err = "No connection" }
        h.post {
            busy = false
            if (arr != null) render(arr)
            else { dropLastBubble(); Toast.makeText(this, err ?: "Couldn't send", Toast.LENGTH_LONG).show() }
        }
    }

    private fun startRec() {
        if (busy) return
        if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), REQ_MIC)
            return
        }
        val f = java.io.File(cacheDir, "chat-voice.m4a").apply { delete() }
        try {
            @Suppress("DEPRECATION")
            val r = if (android.os.Build.VERSION.SDK_INT >= 31) android.media.MediaRecorder(this) else android.media.MediaRecorder()
            r.setAudioSource(android.media.MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(android.media.MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(android.media.MediaRecorder.AudioEncoder.AAC)
            r.setAudioSamplingRate(44100)
            r.setAudioEncodingBitRate(64000)
            r.setAudioChannels(1)
            r.setMaxDuration(300_000)
            r.setOutputFile(f.absolutePath)
            r.setOnInfoListener { _, what, _ ->
                if (what == android.media.MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED) h.post { stopRec(true) }
            }
            r.prepare()
            r.start()
            recorder = r; recFile = f; recStart = System.currentTimeMillis()
            setRecUi(true)
            tickRec()
        } catch (e: Exception) {
            recorder = null
            Toast.makeText(this, "Could not start the microphone", Toast.LENGTH_SHORT).show()
        }
    }

    private fun tickRec() {
        if (recorder == null) return
        val s = ((System.currentTimeMillis() - recStart) / 1000).toInt()
        input.hint = "Recording  %d:%02d   tap the mic to send".format(s / 60, s % 60)
        h.postDelayed({ tickRec() }, 250)
    }

    /** send = true: the voice message is sent; false: the recording is thrown away. */
    private fun stopRec(send: Boolean) {
        val r = recorder ?: return
        recorder = null
        val ms = System.currentTimeMillis() - recStart
        try { r.stop() } catch (e: Exception) { }
        try { r.release() } catch (e: Exception) { }
        setRecUi(false)
        val f = recFile
        if (!send) { f?.delete(); return }
        if (f == null || !f.exists() || f.length() == 0L || ms < 700) { Toast.makeText(this, "Too short. Hold on a little longer", Toast.LENGTH_SHORT).show(); return }
        if (busy) return
        busy = true
        msgsBox.addView(bubble("Sending voice message...", true, System.currentTimeMillis()))
        h.post { scroll.fullScroll(View.FOCUS_DOWN) }
        val secs = (ms / 1000).toInt().coerceAtLeast(1)
        thread { postMedia("audio", f.readBytes(), "", secs) }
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
