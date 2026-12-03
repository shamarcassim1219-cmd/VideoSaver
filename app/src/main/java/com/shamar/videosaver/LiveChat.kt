package com.shamar.videosaver

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.util.Base64
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * LIVE CHAT (Settings -> Live chat). A separate flow from the support tickets:
 * real time, WhatsApp style, own server endpoints (/api/chat/...).
 * When all agent slots are busy the customer waits in a queue and sees the position and the estimated wait.
 */
object LiveChat {
    private fun post(path: String, body: JSONObject): JSONObject? {
        return try {
            val conn = URL(License.SERVER + path).openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.connectTimeout = 10_000
            conn.readTimeout = 15_000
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
    }

    private fun appVersion(c: Context): String = try {
        c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: ""
    } catch (e: Exception) {
        ""
    }

    private fun dev(c: Context) = License.deviceId(c)

    /** First message: opens the chat. */
    fun start(c: Context, text: String, image: String?): JSONObject? {
        val last = License.lastReason(c)
        val info = JSONObject()
            .put("model", Build.MANUFACTURER + " " + Build.MODEL)
            .put("android", Build.VERSION.RELEASE)
            .put("app", appVersion(c))
            .put("code", last?.first ?: "")
            .put("err", last?.second ?: "")
        val body = JSONObject()
            .put("device", dev(c))
            .put("key", License.savedKey(c))
            .put("text", text)
            .put("info", info)
        if (image != null) body.put("image", image)
        return post("/api/chat/start", body)
    }

    fun send(c: Context, text: String, image: String?): JSONObject? {
        val body = JSONObject().put("device", dev(c)).put("text", text)
        if (image != null) body.put("image", image)
        return post("/api/chat/send", body)
    }

    fun poll(c: Context, since: Long, typing: Boolean): JSONObject? =
        post("/api/chat/poll", JSONObject().put("device", dev(c)).put("since", since).put("typing", typing))

    fun close(c: Context): JSONObject? = post("/api/chat/close", JSONObject().put("device", dev(c)))

    fun image(c: Context, id: Long): Bitmap? {
        val r = post("/api/chat/image", JSONObject().put("device", dev(c)).put("id", id)) ?: return null
        val b64 = r.optString("img")
        if (b64.isEmpty()) return null
        return try {
            val bytes = Base64.decode(b64, Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (e: Exception) {
            null
        }
    }
}

class LiveChatActivity : AppCompatActivity() {
    // WhatsApp-like dark palette
    private val cBg = Color.parseColor("#0B141A")
    private val cBar = Color.parseColor("#1F2C34")
    private val cIn = Color.parseColor("#202C33")
    private val cOut = Color.parseColor("#005C4B")
    private val cText = Color.parseColor("#E9EDEF")
    private val cMuted = Color.parseColor("#8696A0")
    private val cGreen = Color.parseColor("#00A884")
    private val cBlueTick = Color.parseColor("#53BDEB")
    private val cChip = Color.parseColor("#182229")
    private val cWarn = Color.parseColor("#FFD279")

    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            poll()
            handler.postDelayed(this, 2500)
        }
    }

    private var chatId = ""
    private var status = ""          // "", wait, live, done
    private var lastId = 0L
    private val seen = HashSet<Long>()
    private var lastDay = ""
    private var adminRead = 0L
    private val ticks = LinkedHashMap<Long, TextView>() // my messages -> tick view
    private var fresh = false        // customer chose "start a new chat" after one ended
    private var busy = false
    private var polling = false
    private var pendingImage: String? = null
    private var lastTyped = 0L

    private lateinit var titleView: TextView
    private lateinit var subView: TextView
    private lateinit var endBtn: TextView
    private lateinit var banner: TextView
    private lateinit var scroll: ScrollView
    private lateinit var list: LinearLayout
    private lateinit var typingRow: TextView
    private lateinit var composer: LinearLayout
    private lateinit var input: EditText
    private lateinit var attachBtn: ImageView
    private lateinit var closedBar: LinearLayout
    private lateinit var offBar: LinearLayout
    private var lcOpen = true       // false = the admin closed the live chat (or is not there): customers only see "Closed"

    private val pickImage = registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) attach(uri)
    }

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun shape(fill: Int, radius: Int) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = px(radius).toFloat()
    }
    private fun label(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t
        textSize = size
        setTextColor(color)
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }
    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_LONG).show()
    private val timeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = cBar
        window.navigationBarColor = cBg

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
        }

        // ---- header ----
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(cBar)
            setPadding(px(6), px(8), px(10), px(8))
        }
        val back = ImageView(this).apply {
            setImageResource(R.drawable.ic_back)
            setColorFilter(cText)
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Back"
            setOnClickListener { finish() }
        }
        header.addView(back, LinearLayout.LayoutParams(px(40), px(40)))
        val avatar = TextView(this).apply {
            text = "V"
            textSize = 17f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cGreen) }
        }
        header.addView(avatar, LinearLayout.LayoutParams(px(40), px(40)).apply { leftMargin = px(2) })
        val titles = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        titleView = label("Vidro Support", 16f, cText, true)
        subView = label("Live chat", 12f, cMuted)
        titles.addView(titleView)
        titles.addView(subView)
        header.addView(titles, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(10) })
        endBtn = label("End chat", 13f, Color.parseColor("#F28B82"), true).apply {
            setPadding(px(10), px(8), px(10), px(8))
            visibility = View.GONE
            setOnClickListener { confirmEnd() }
        }
        header.addView(endBtn)
        root.addView(header, LinearLayout.LayoutParams(-1, -2))

        // ---- queue / offline banner ----
        banner = label("", 13f, cWarn).apply {
            setPadding(px(14), px(9), px(14), px(9))
            setBackgroundColor(cChip)
            visibility = View.GONE
        }
        root.addView(banner, LinearLayout.LayoutParams(-1, -2))

        // ---- messages ----
        scroll = ScrollView(this).apply { isFillViewport = true }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(10), px(8), px(10), px(8))
        }
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        col.addView(list, LinearLayout.LayoutParams(-1, -2))
        typingRow = label("typing...", 12.5f, cMuted).apply {
            setPadding(px(12), px(8), px(12), px(8))
            background = shape(cIn, 14)
            visibility = View.GONE
        }
        col.addView(typingRow, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(6) })
        scroll.addView(col, FrameLayout.LayoutParams(-1, -2))
        root.addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))

        // ---- composer ----
        composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.BOTTOM
            setPadding(px(8), px(6), px(8), px(8))
        }
        val pill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = shape(cBar, 24)
            setPadding(px(14), px(2), px(6), px(2))
        }
        input = EditText(this).apply {
            hint = "Message"
            setHintTextColor(cMuted)
            setTextColor(cText)
            textSize = 16f
            background = null
            minHeight = px(44)
            maxLines = 5
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            addTextChangedListener(object : TextWatcher {
                override fun afterTextChanged(s: Editable?) { if (!s.isNullOrEmpty()) lastTyped = System.currentTimeMillis() }
                override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
                override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
            })
        }
        pill.addView(input, LinearLayout.LayoutParams(0, -2, 1f))
        attachBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_attach)
            setColorFilter(cMuted)
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Photo"
            setOnClickListener { togglePhoto() }
        }
        pill.addView(attachBtn, LinearLayout.LayoutParams(px(40), px(40)))
        composer.addView(pill, LinearLayout.LayoutParams(0, -2, 1f))
        val sendBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_send)
            scaleType = ImageView.ScaleType.CENTER
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cGreen) }
            contentDescription = "Send"
            setOnClickListener { sendMessage() }
        }
        composer.addView(sendBtn, LinearLayout.LayoutParams(px(48), px(48)).apply { leftMargin = px(6) })
        root.addView(composer, LinearLayout.LayoutParams(-1, -2))

        // ---- closed bar ----
        closedBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(cBar)
            setPadding(px(16), px(12), px(16), px(14))
            visibility = View.GONE
        }
        closedBar.addView(label("This chat has ended.", 13.5f, cMuted))
        closedBar.addView(label("Start a new chat", 15f, Color.WHITE, true).apply {
            gravity = Gravity.CENTER
            background = shape(cGreen, 22)
            setPadding(px(22), px(11), px(22), px(11))
            setOnClickListener { startNewChat() }
        }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(10) })
        root.addView(closedBar, LinearLayout.LayoutParams(-1, -2))

        // ---- "Closed" bar (live chat switched off by the admin) ----
        offBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(cBar)
            setPadding(px(16), px(16), px(16), px(18))
            visibility = View.GONE
        }
        offBar.addView(label("Closed", 17f, Color.WHITE, true))
        root.addView(offBar, LinearLayout.LayoutParams(-1, -2))

        setContentView(root)
        welcome()
    }

    override fun onResume() {
        super.onResume()
        handler.post(ticker)
    }

    override fun onPause() {
        handler.removeCallbacks(ticker)
        super.onPause()
    }

    // ---------------- helpers for the message list ----------------

    private fun welcome() {
        list.removeAllViews()
        ticks.clear()
        seen.clear()
        lastDay = ""
        lastId = 0L
        addSystem("Send a message to start a live chat with Vidro support.")
    }

    private fun addSystem(t: String) {
        val v = label(t, 12.5f, cText).apply {
            gravity = Gravity.CENTER
            background = shape(Color.parseColor("#22FFD279"), 10)
            setPadding(px(12), px(6), px(12), px(6))
        }
        list.addView(v, LinearLayout.LayoutParams(-2, -2).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            topMargin = px(8)
            bottomMargin = px(4)
        })
    }

    private fun dayText(t: Long): String {
        val a = Calendar.getInstance().apply { timeInMillis = t }
        val n = Calendar.getInstance()
        val y = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, -1) }
        fun same(x: Calendar, z: Calendar) = x.get(Calendar.YEAR) == z.get(Calendar.YEAR) && x.get(Calendar.DAY_OF_YEAR) == z.get(Calendar.DAY_OF_YEAR)
        return when {
            same(a, n) -> "Today"
            same(a, y) -> "Yesterday"
            else -> SimpleDateFormat("d MMM yyyy", Locale.getDefault()).format(Date(t))
        }
    }

    private fun tickText(id: Long): Pair<String, Int> =
        if (id <= adminRead) "\u2713\u2713" to cBlueTick else "\u2713" to cMuted

    private fun addMessage(m: JSONObject) {
        val id = m.optLong("id")
        if (!seen.add(id)) return
        val t = m.optLong("t")
        val sender = m.optString("sender")
        val day = dayText(t)
        if (day != lastDay) {
            lastDay = day
            addSystem(day)
        }
        if (sender == "sys") {
            addSystem(m.optString("text"))
            return
        }
        val mine = sender == "user"
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                setColor(if (mine) cOut else cIn)
                val big = px(12).toFloat()
                val small = px(3).toFloat()
                // top-left, top-right, bottom-right, bottom-left (each corner = 2 values)
                cornerRadii = if (mine) floatArrayOf(big, big, small, small, big, big, big, big)
                else floatArrayOf(small, small, big, big, big, big, big, big)
            }
            setPadding(px(10), px(6), px(10), px(5))
        }
        if (m.optBoolean("img")) {
            val iv = ImageView(this).apply {
                adjustViewBounds = true
                scaleType = ImageView.ScaleType.FIT_CENTER
                setBackgroundColor(Color.parseColor("#14000000"))
            }
            box.addView(iv, LinearLayout.LayoutParams(px(220), px(150)))
            val c = applicationContext
            thread {
                val bmp = LiveChat.image(c, id)
                runOnUiThread {
                    if (bmp != null && !isFinishing) {
                        iv.setImageBitmap(bmp)
                        iv.layoutParams = LinearLayout.LayoutParams(px(220), -2)
                        iv.setOnClickListener { showFull(bmp) }
                    }
                }
            }
        }
        val text = m.optString("text")
        if (text.isNotEmpty()) {
            box.addView(TextView(this).apply {
                this.text = text
                textSize = 15f
                setTextColor(cText)
                setTextIsSelectable(false)
                maxWidth = (resources.displayMetrics.widthPixels * 0.76f).toInt()
            })
        }
        val meta = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
        }
        meta.addView(label(timeFmt.format(Date(t)), 10.5f, if (mine) Color.parseColor("#A8C9BF") else cMuted))
        if (mine) {
            val (tt, col) = tickText(id)
            val tv = label(tt, 11f, col, true).apply { setPadding(px(4), 0, 0, 0) }
            ticks[id] = tv
            meta.addView(tv)
        }
        box.addView(meta, LinearLayout.LayoutParams(-2, -2).apply { gravity = Gravity.END })
        list.addView(box, LinearLayout.LayoutParams(-2, -2).apply {
            topMargin = px(4)
            gravity = if (mine) Gravity.END else Gravity.START
            if (mine) leftMargin = px(40) else rightMargin = px(40)
        })
    }

    private fun refreshTicks() {
        for ((id, tv) in ticks) {
            val (tt, col) = tickText(id)
            if (tv.text.toString() != tt) tv.text = tt
            tv.setTextColor(col)
        }
    }

    private fun showFull(bmp: Bitmap) {
        val iv = ImageView(this).apply {
            setImageBitmap(bmp)
            setBackgroundColor(Color.BLACK)
            scaleType = ImageView.ScaleType.FIT_CENTER
        }
        val d = AlertDialog.Builder(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen).setView(iv).create()
        iv.setOnClickListener { d.dismiss() }
        d.show()
    }

    // ---------------- server loop ----------------

    private fun poll() {
        if (polling) return
        polling = true
        val c = applicationContext
        val since = lastId
        val typing = input.text.isNotEmpty() && System.currentTimeMillis() - lastTyped < 4000
        thread {
            val r = LiveChat.poll(c, since, typing)
            runOnUiThread {
                polling = false
                if (isFinishing || r == null || !r.optBoolean("ok")) return@runOnUiThread
                applyPoll(r, since)
            }
        }
    }

    private fun applyPoll(r: JSONObject, since: Long) {
        val chat = r.optJSONObject("chat")
        val online = r.optBoolean("agent_online")
        lcOpen = r.optBoolean("open", true)
        if (chat == null || (fresh && chat.optString("status") == "done")) {
            status = ""
            setHeader("", online, false, 0, 0)
            showBars()
            return
        }
        val id = chat.optString("id")
        if (id != chatId) {
            // a different chat (a new one started): show it from its first message
            chatId = id
            welcomeReset()
            if (since != 0L) { poll(); return }
        }
        status = chat.optString("status")
        adminRead = r.optLong("admin_read")
        val atBottom = scroll.getChildAt(0).bottom - (scroll.height + scroll.scrollY) < px(120)
        val arr = r.optJSONArray("messages")
        var added = false
        if (arr != null) {
            for (i in 0 until arr.length()) {
                val m = arr.getJSONObject(i)
                if (!seen.contains(m.optLong("id"))) added = true
                addMessage(m)
                lastId = maxOf(lastId, m.optLong("id"))
            }
        }
        refreshTicks()
        val typingAgent = r.optBoolean("agent_typing")
        typingRow.visibility = if (typingAgent) View.VISIBLE else View.GONE
        setHeader(status, online, typingAgent, r.optInt("queue_pos"), r.optInt("eta_min"))
        showBars()
        if (added && (atBottom || since == 0L)) scrollDown()
    }

    private fun welcomeReset() {
        list.removeAllViews()
        ticks.clear()
        seen.clear()
        lastDay = ""
        lastId = 0L
    }

    private fun scrollDown() { scroll.post { scroll.fullScroll(View.FOCUS_DOWN) } }

    private fun setHeader(st: String, online: Boolean, typing: Boolean, pos: Int, eta: Int) {
        subView.text = when {
            !lcOpen -> "Closed"
            st == "done" -> "Chat ended"
            typing -> "typing..."
            st == "wait" -> "Waiting in queue"
            online -> "online"
            else -> "Live chat"
        }
        when {
            !lcOpen -> banner.visibility = View.GONE
            st == "wait" -> {
                banner.text = "You are number $pos in line. Estimated wait: about $eta min.\nKeep writing if you like: an agent will read everything when your turn comes."
                banner.visibility = View.VISIBLE
            }
            else -> banner.visibility = View.GONE
        }
        endBtn.visibility = if (st == "wait" || st == "live") View.VISIBLE else View.GONE
    }

    private fun showBars() {
        val ended = status == "done" && !fresh
        composer.visibility = if (ended || !lcOpen) View.GONE else View.VISIBLE
        closedBar.visibility = if (ended && lcOpen) View.VISIBLE else View.GONE
        offBar.visibility = if (lcOpen) View.GONE else View.VISIBLE
    }

    private fun startNewChat() {
        fresh = true
        chatId = ""
        status = ""
        welcomeReset()
        addSystem("Send a message to start a new live chat.")
        showBars()
        input.requestFocus()
    }

    private fun sendMessage() {
        if (busy) return
        val text = input.text.toString().trim()
        val img = pendingImage
        if (text.isEmpty() && img == null) return
        busy = true
        val c = applicationContext
        val starting = status == "" || status == "done"
        thread {
            val r = if (starting) LiveChat.start(c, text, img) else LiveChat.send(c, text, img)
            runOnUiThread {
                busy = false
                if (r == null) {
                    toast("No connection. Check your internet and try again.")
                } else if (r.optBoolean("ok")) {
                    input.setText("")
                    pendingImage = null
                    updateAttach()
                    if (starting) { fresh = false; welcomeReset() }
                    poll()
                } else if (r.optString("code") == "off") {
                    lcOpen = false
                    showBars()
                    toast("Live chat is closed right now.")
                } else if (r.optString("code") == "closed") {
                    status = "done"
                    showBars()
                    toast("This chat has ended. Start a new one.")
                } else {
                    toast(r.optString("error", "Could not send"))
                }
            }
        }
    }

    private fun confirmEnd() {
        AlertDialog.Builder(this)
            .setMessage(if (status == "wait") "Leave the queue and end this chat?" else "End this chat? You can start a new one any time.")
            .setPositiveButton("End chat") { _, _ ->
                val c = applicationContext
                thread {
                    LiveChat.close(c)
                    runOnUiThread { poll() }
                }
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    // ---------------- photo ----------------

    private fun togglePhoto() {
        if (pendingImage != null) {
            pendingImage = null
            updateAttach()
        } else {
            pickImage.launch("image/*")
        }
    }

    private fun attach(uri: Uri) {
        val c = applicationContext
        toast("Preparing photo...")
        thread {
            val b64 = Support.encodeImage(c, uri)
            runOnUiThread {
                if (b64 == null) toast("Could not read this photo")
                else {
                    pendingImage = b64
                    updateAttach()
                    toast("Photo added. Press send.")
                }
            }
        }
    }

    private fun updateAttach() {
        attachBtn.setColorFilter(if (pendingImage != null) cGreen else cMuted)
    }
}
