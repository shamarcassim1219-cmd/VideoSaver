package com.shamar.videosaver

import android.content.Context
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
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
import android.text.InputType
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
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/** Support TICKETS with the license server: one request per phone. Requests wait in a queue (position + estimated wait) and open when it is their turn. Live chat is a separate flow (LiveChatActivity). */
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
    private fun seenMsg(c: Context): Long = prefs(c).getLong("seenMsg", 0L)
    fun markSeen(c: Context, id: Long) { prefs(c).edit().putLong("seenMsg", id).apply() }

    private fun post(path: String, body: JSONObject): JSONObject? {
        return try {
            val conn = URL(License.SERVER + path).openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.connectTimeout = 12_000
            conn.readTimeout = 20_000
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

    /** New request (first message). Call from a background thread. Returns null when there is no connection. */
    fun send(c: Context, category: String, key: String, message: String, contact: String, image: String?): JSONObject? {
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
        if (image != null) body.put("image", image)
        return post("/api/support", body)
    }

    /** One more message in the open request. */
    fun reply(c: Context, text: String, image: String?): JSONObject? {
        val body = JSONObject().put("device", License.deviceId(c)).put("text", text)
        if (image != null) body.put("image", image)
        return post("/api/support/msg", body)
    }

    /** {ok, ticket:{id,status,...}|null, messages:[{id,sender,text,img}]} */
    fun thread(c: Context): JSONObject? = post("/api/support/thread", JSONObject().put("device", License.deviceId(c)))

    /** Photo of one message (base64 JPEG) decoded to a Bitmap, or null. Call from a background thread. */
    fun image(c: Context, id: Long): Bitmap? {
        val r = post("/api/support/image", JSONObject().put("device", License.deviceId(c)).put("id", id)) ?: return null
        val b64 = r.optString("img")
        if (b64.isEmpty()) return null
        return try {
            val bytes = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (e: Exception) { null }
    }

    fun close(c: Context): JSONObject? = post("/api/support/close", JSONObject().put("device", License.deviceId(c)))

    fun lastAdminId(r: JSONObject): Long {
        val arr = r.optJSONArray("messages") ?: return 0L
        var id = 0L
        for (i in 0 until arr.length()) {
            val m = arr.getJSONObject(i)
            if (m.optString("sender") == "admin") id = m.optLong("id")
        }
        return id
    }

    /** True when support wrote something the customer has not seen yet. Call from a background thread. */
    fun hasUnread(c: Context): Boolean {
        val r = thread(c) ?: return false
        return lastAdminId(r) > seenMsg(c)
    }

    /** Shrinks a photo to about 1280 px JPEG (under ~280 KB) and returns it as base64, or null if it cannot be read. */
    fun encodeImage(c: Context, uri: Uri): String? {
        try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            c.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (bounds.outWidth / sample > 2400 || bounds.outHeight / sample > 2400) sample *= 2
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val src = c.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) } ?: return null
            var maxSide = 1280f
            for (round in 0 until 4) {
                val scale = minOf(1f, maxSide / maxOf(src.width, src.height))
                val bmp = if (scale < 1f)
                    Bitmap.createScaledBitmap(src, (src.width * scale).toInt(), (src.height * scale).toInt(), true)
                else src
                for (q in intArrayOf(70, 55, 40)) {
                    val out = ByteArrayOutputStream()
                    bmp.compress(Bitmap.CompressFormat.JPEG, q, out)
                    val b64 = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
                    if (b64.length <= 280_000) return b64
                }
                maxSide *= 0.7f
            }
            return null
        } catch (e: Exception) {
            return null
        }
    }
}

class SupportActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#101715")
    private val cCard = Color.parseColor("#18211E")
    private val cLine = Color.parseColor("#29372F")
    private val cText = Color.parseColor("#EDF1EA")
    private val cMuted = Color.parseColor("#A3AEA5")
    private val cBlue = Color.parseColor("#3D8062")

    private var cat = "key"
    private var wasLocked = false
    private var leaving = false
    private var lastRecheck = 0L
    private var pendingImage: String? = null
    private var wantNew = false
    private var busy = false
    private var refreshing = false
    private var lastSig = ""
    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            checkActivated()
            refresh()
            handler.postDelayed(this, 6000)
        }
    }

    private val chips = ArrayList<Pair<String, TextView>>()

    // new-request form
    private lateinit var formView: ScrollView
    private lateinit var msgBox: EditText
    private lateinit var keyBox: EditText
    private lateinit var contactBox: EditText
    private lateinit var sendBtn: TextView
    private lateinit var note: TextView
    private lateinit var formAttach: TextView

    // chat
    private lateinit var loading: TextView
    private lateinit var chatView: LinearLayout
    private lateinit var chatScroll: ScrollView
    private lateinit var chatList: LinearLayout
    private lateinit var chatStatus: TextView
    private lateinit var closeBtn: TextView
    private lateinit var composer: LinearLayout
    private lateinit var chatInput: EditText
    private lateinit var chatAttach: TextView
    private lateinit var attachNote: TextView
    private lateinit var closedBar: LinearLayout

    private val pickImage = registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) attach(uri)
    }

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
        setHintTextColor(Color.parseColor("#77847A"))
        textSize = 15f
        background = shape(Color.parseColor("#131C17"), 14, cLine)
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

    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_LONG).show()

    /** Round back arrow for the top-left of every screen of this page. */
    private fun backIcon() = ImageView(this).apply {
        setImageResource(R.drawable.ic_back)
        setColorFilter(cText)
        contentDescription = "Back"
        scaleType = ImageView.ScaleType.CENTER
        background = shape(Color.parseColor("#29372F"), 10)
        setOnClickListener { finish() }
    }

    /** The key got activated while this page was open: go straight to the home screen. */
    private fun goHome() {
        if (leaving) return
        leaving = true
        toast("Activated \u00b7 " + License.timeLeftText(this))
        startActivity(
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        )
        finish()
    }

    /** Only when the app was locked on arrival: quietly re-check the saved key; if it works now, go home. */
    private fun checkActivated() {
        if (!wasLocked || leaving) return
        if (License.status(this) == License.Status.OK) { goHome(); return }
        val now = System.currentTimeMillis()
        if (now - lastRecheck < 10_000 || License.savedKey(this).isEmpty()) return
        lastRecheck = now
        val c = applicationContext
        thread {
            val r = License.activate(c, null)
            if (r is License.Result.Ok) runOnUiThread { if (!isFinishing) goHome() }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = cBg
        window.navigationBarColor = cBg

        wasLocked = License.status(this) != License.Status.OK
        cat = when (License.lastReason(this)?.first) {
            "devices" -> "device"
            "revoked", "expired" -> "renew"
            else -> "key"
        }

        val root = FrameLayout(this).apply { setBackgroundColor(cBg) }
        buildForm()
        buildChat()
        loading = label("Loading...", 15f, cMuted, false, true)
        root.addView(loading, FrameLayout.LayoutParams(-1, -1))
        root.addView(formView, FrameLayout.LayoutParams(-1, -1))
        root.addView(chatView, FrameLayout.LayoutParams(-1, -1))
        formView.visibility = View.GONE
        chatView.visibility = View.GONE
        setContentView(root)
        pick(cat)
    }

    override fun onResume() {
        super.onResume()
        handler.post(ticker)
    }

    override fun onPause() {
        handler.removeCallbacks(ticker)
        super.onPause()
    }

    // ---------------- new request form ----------------

    private fun buildForm() {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(20), px(36), px(20), px(28))
        }
        formView = ScrollView(this).apply {
            isFillViewport = true
            addView(col, LinearLayout.LayoutParams(-1, -2))
        }

        col.addView(backIcon(), LinearLayout.LayoutParams(px(35), px(35)).apply { bottomMargin = px(14) })
        col.addView(label("Support", 21f, cText, true))
        col.addView(label("Tell us what is wrong. We read every message and reply here.", 14f, cMuted).apply {
            setPadding(0, px(6), 0, px(14))
        })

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
            // key is not shown here; if left empty the saved key is still sent to support in the background
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        }
        col.addView(keyBox, LinearLayout.LayoutParams(-1, -2))

        msgBox = field("", true)
        col.addView(msgBox, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })

        formAttach = label("Attach a photo", 14f, cBlue, true).apply {
            setPadding(px(2), px(12), px(2), px(12))
            setOnClickListener { togglePhoto() }
        }
        col.addView(formAttach)

        contactBox = field("WhatsApp number (optional)", false).apply {
            setText(Support.savedContact(this@SupportActivity))
            inputType = InputType.TYPE_CLASS_PHONE
        }
        col.addView(contactBox, LinearLayout.LayoutParams(-1, -2))

        sendBtn = label("Send to support", 15f, Color.WHITE, true, true).apply {
            background = shape(cBlue, 10)
            setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { sendNew() }
        }
        col.addView(sendBtn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })

    }

    private fun pick(code: String) {
        cat = code
        for ((c, tv) in chips) {
            val on = c == code
            tv.background = shape(if (on) Color.parseColor("#203B30") else cCard, 14, if (on) cBlue else cLine)
        }
        if (code == "device") {
            msgBox.hint = "Anything to add? (optional)"
            note.text = "Your new Device ID, key and phone model are sent automatically. Nothing to copy."
        } else {
            msgBox.hint = "Describe the problem"
            note.text = "Your key, Device ID, phone model and the last error are sent automatically."
        }
    }

    private fun sendNew() {
        if (busy) return
        val msg = msgBox.text.toString().trim()
        if (msg.isEmpty() && pendingImage == null && cat != "device") {
            toast("Please write a short message")
            return
        }
        busy = true
        sendBtn.text = "Sending..."
        val raw = keyBox.text.toString()
        val key = License.extractKey(raw) ?: raw.trim().ifEmpty { License.savedKey(this) }
        val contact = contactBox.text.toString().trim()
        val category = cat
        val img = pendingImage
        val c = applicationContext
        thread {
            val r = Support.send(c, category, key, msg, contact, img)
            runOnUiThread {
                busy = false
                sendBtn.text = "Send to support"
                if (r == null) {
                    toast("No connection. Check your internet and try again.")
                } else if (r.optBoolean("ok")) {
                    Support.saveContact(c, contact)
                    msgBox.setText("")
                    pendingImage = null
                    updateAttach()
                    wantNew = false
                    lastSig = ""
                    refresh()
                } else {
                    toast(r.optString("error", "Could not send"))
                }
            }
        }
    }

    // ---------------- chat ----------------

    private fun buildChat() {
        chatView = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(16), px(30), px(16), px(12))
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        header.addView(backIcon(), LinearLayout.LayoutParams(px(35), px(35)).apply { rightMargin = px(12) })
        header.addView(label("Support", 19f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
        closeBtn = label("Close chat", 13f, Color.parseColor("#D9857D"), true).apply {
            setPadding(px(10), px(8), px(4), px(8))
            setOnClickListener { confirmClose() }
        }
        header.addView(closeBtn)
        chatView.addView(header)
        chatStatus = label("", 12f, cMuted).apply { setPadding(0, 0, 0, px(8)) }
        chatView.addView(chatStatus)

        chatList = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        chatScroll = ScrollView(this).apply { addView(chatList, LinearLayout.LayoutParams(-1, -2)) }
        chatView.addView(chatScroll, LinearLayout.LayoutParams(-1, 0, 1f))

        closedBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, px(10), 0, 0)
            visibility = View.GONE
        }
        closedBar.addView(label("This request is closed.", 13f, cMuted, false, true))
        closedBar.addView(label("Start a new request", 15f, Color.WHITE, true, true).apply {
            background = shape(cBlue, 10)
            setPadding(px(14), px(12), px(14), px(12))
            setOnClickListener {
                wantNew = true
                lastSig = ""
                refresh()
            }
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })
        chatView.addView(closedBar)

        attachNote = label("Photo attached - tap to remove", 12f, cBlue, true).apply {
            setPadding(px(2), px(8), px(2), px(4))
            visibility = View.GONE
            setOnClickListener { togglePhoto() }
        }
        chatView.addView(attachNote)

        composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, px(8), 0, 0)
        }
        chatAttach = label("Photo", 14f, cBlue, true, true).apply {
            background = shape(Color.TRANSPARENT, 14, cLine)
            setPadding(px(12), px(12), px(12), px(12))
            setOnClickListener { togglePhoto() }
        }
        composer.addView(chatAttach, LinearLayout.LayoutParams(-2, -2))
        chatInput = field("Write a message", true).apply {
            minLines = 1
            maxLines = 4
        }
        composer.addView(chatInput, LinearLayout.LayoutParams(0, -2, 1f).apply {
            leftMargin = px(8); rightMargin = px(8)
        })
        composer.addView(label("Send", 10f, Color.WHITE, true, true).apply {
            background = shape(cBlue, 10)
            setPadding(px(14), px(12), px(14), px(12))
            setOnClickListener { sendChat() }
        }, LinearLayout.LayoutParams(-2, -2))
        chatView.addView(composer)
    }

    private val photoCache = HashMap<Long, Bitmap>()

    private fun showFull(bmp: Bitmap) {
        val iv = ImageView(this).apply {
            setImageBitmap(bmp)
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.BLACK)
        }
        val d = AlertDialog.Builder(this).setView(iv).create()
        iv.setOnClickListener { d.dismiss() }
        d.show()
        d.window?.setLayout(-1, -2)
    }

    private fun bubble(m: JSONObject) {
        val sender = m.optString("sender")
        val text = m.optString("text")
        if (sender == "sys") {
            chatList.addView(label(text, 11f, cMuted, false, true).apply { setPadding(0, px(6), 0, px(2)) },
                LinearLayout.LayoutParams(-1, -2))
            return
        }
        val mine = sender == "user"
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(if (mine) cBlue else cCard, 14, if (mine) 0 else cLine)
            setPadding(px(10), px(7), px(10), px(7))
        }
        if (m.optBoolean("img")) {
            val id = m.optLong("id")
            val w = (resources.displayMetrics.widthPixels * 0.55).toInt()
            val iv = ImageView(this).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                setBackgroundColor(Color.parseColor("#131C17"))
                clipToOutline = true
                outlineProvider = object : android.view.ViewOutlineProvider() {
                    override fun getOutline(v: View, o: android.graphics.Outline) {
                        o.setRoundRect(0, 0, v.width, v.height, px(10).toFloat())
                    }
                }
            }
            box.addView(iv, LinearLayout.LayoutParams(w, (w * 0.75).toInt()).apply {
                bottomMargin = if (text.isNotEmpty()) px(6) else 0
            })
            val cached = photoCache[id]
            if (cached != null) {
                iv.setImageBitmap(cached)
                iv.setOnClickListener { showFull(cached) }
            } else {
                val c = applicationContext
                thread {
                    val bmp = Support.image(c, id)
                    runOnUiThread {
                        if (bmp != null) {
                            photoCache[id] = bmp
                            iv.setImageBitmap(bmp)
                            iv.setOnClickListener { showFull(bmp) }
                        }
                    }
                }
            }
        }
        if (text.isNotEmpty()) {
            box.addView(label(text, 14f, if (mine) Color.WHITE else cText))
            val key = Regex("VID(?:-[A-Z0-9]{4}){4}").find(text)?.value
            if (!mine && key != null) {
                val card = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    background = shape(Color.parseColor("#203B30"), 12, cBlue)
                    setPadding(px(12), px(8), px(8), px(8))
                }
                card.addView(TextView(this).apply {
                    this.text = key
                    textSize = 14f
                    typeface = Typeface.MONOSPACE
                    setTypeface(typeface, Typeface.BOLD)
                    setTextColor(cText)
                    setTextIsSelectable(true)
                }, LinearLayout.LayoutParams(0, -2, 1f))
                fun iconBtn(res: Int, desc: String, onClick: () -> Unit) = ImageView(this).apply {
                    setImageResource(res)
                    setColorFilter(cText)
                    contentDescription = desc
                    scaleType = ImageView.ScaleType.CENTER
                    background = shape(Color.parseColor("#29372F"), 10)
                    setOnClickListener { onClick() }
                }
                card.addView(iconBtn(R.drawable.ic_copy, "Copy key") {
                    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    clipboard.setPrimaryClip(ClipData.newPlainText("Vidro license key", key))
                    toast("Key copied")
                }, LinearLayout.LayoutParams(px(38), px(38)).apply { leftMargin = px(8) })
                if (wasLocked) {
                    card.addView(iconBtn(R.drawable.ic_check, "Activate") {
                        toast("Activating...")
                        val c = applicationContext
                        thread {
                            val r = License.activate(c, key)
                            runOnUiThread {
                                if (isFinishing) return@runOnUiThread
                                if (r is License.Result.Ok) goHome() else toast("Could not activate yet. Try again in a moment.")
                            }
                        }
                    }, LinearLayout.LayoutParams(px(38), px(38)).apply { leftMargin = px(6) })
                }
                box.addView(card, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })
            }
        }
        chatList.addView(box, LinearLayout.LayoutParams(-2, -2).apply {
            topMargin = px(6)
            gravity = if (mine) Gravity.END else Gravity.START
        })
    }

    private fun refresh() {
        if (refreshing) return
        refreshing = true
        val c = applicationContext
        thread {
            val r = Support.thread(c)
            runOnUiThread {
                refreshing = false
                if (isFinishing) return@runOnUiThread
                if (r != null && r.optBoolean("ok")) {
                    render(r)
                } else if (loading.visibility == View.VISIBLE) {
                    loading.text = "No connection. Trying again..."
                }
            }
        }
    }

    private fun render(r: JSONObject) {
        val t = r.optJSONObject("ticket")
        val status = t?.optString("status") ?: ""
        val open = status == "open"
        val queued = status == "queued"
        val active = open || queued
        loading.visibility = View.GONE
        if (t == null || (!active && wantNew)) {
            formView.visibility = View.VISIBLE
            chatView.visibility = View.GONE
            return
        }
        formView.visibility = View.GONE
        chatView.visibility = View.VISIBLE
        closeBtn.visibility = if (active) View.VISIBLE else View.GONE
        closeBtn.text = if (queued) "Cancel request" else "Close chat"
        composer.visibility = if (open) View.VISIBLE else View.GONE
        closedBar.visibility = if (active) View.GONE else View.VISIBLE
        updateAttach()
        val pos = r.optInt("queue_pos", 0)
        val total = r.optInt("queue_total", pos)
        val eta = r.optInt("eta_min", 0)
        chatStatus.text = when {
            queued -> "You are number $pos in the queue" + (if (total > 1) " ($total waiting)" else "") +
                ".\nEstimated wait: about $eta min.\nYour request opens by itself when it is your turn. You do not need to do anything. You can leave this screen and come back."
            open -> "It is your turn. Support is with you. We reply here. You can close this chat any time."
            else -> "This request is closed."
        }

        val arr = r.optJSONArray("messages") ?: JSONArray()
        val lastId = if (arr.length() > 0) arr.getJSONObject(arr.length() - 1).optLong("id") else 0L
        val sig = arr.length().toString() + ":" + lastId + ":" + status
        if (sig != lastSig) {
            lastSig = sig
            chatList.removeAllViews()
            for (i in 0 until arr.length()) bubble(arr.getJSONObject(i))
            chatScroll.post { chatScroll.fullScroll(View.FOCUS_DOWN) }
        }
        val adminId = Support.lastAdminId(r)
        if (adminId > 0) Support.markSeen(applicationContext, adminId)
    }

    private fun sendChat() {
        if (busy) return
        val text = chatInput.text.toString().trim()
        val img = pendingImage
        if (text.isEmpty() && img == null) return
        busy = true
        val c = applicationContext
        thread {
            val r = Support.reply(c, text, img)
            runOnUiThread {
                busy = false
                if (r == null) {
                    toast("No connection. Check your internet and try again.")
                } else if (r.optBoolean("ok")) {
                    chatInput.setText("")
                    pendingImage = null
                    updateAttach()
                    refresh()
                } else {
                    toast(r.optString("error", "Could not send"))
                    refresh()
                }
            }
        }
    }

    private fun confirmClose() {
        AlertDialog.Builder(this)
            .setMessage("Close this request? If you are still waiting, you will lose your place in the queue. You can start a new one any time.")
            .setPositiveButton("Close") { _, _ ->
                val c = applicationContext
                thread {
                    Support.close(c)
                    runOnUiThread { refresh() }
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
        formAttach.text = "Preparing photo..."
        chatAttach.text = "..."
        val c = applicationContext
        thread {
            val b64 = Support.encodeImage(c, uri)
            runOnUiThread {
                if (b64 == null) toast("Could not read this photo")
                pendingImage = b64
                updateAttach()
            }
        }
    }

    private fun updateAttach() {
        val on = pendingImage != null
        formAttach.text = if (on) "Photo attached - tap to remove" else "Attach a photo"
        chatAttach.text = if (on) "Photo (1)" else "Photo"
        attachNote.visibility = if (on && composer.visibility == View.VISIBLE) View.VISIBLE else View.GONE
    }
}
