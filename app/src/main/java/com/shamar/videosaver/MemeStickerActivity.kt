package com.shamar.videosaver

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.TextWatcher
import android.util.Base64
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

/**
 * Meme sticker maker (Settings → Bots → WhatsApp Bot → Meme sticker).
 * Pick a photo, add meme text, record a voice (or pick a sound), and the bot sends
 * the sticker + its voice to your own WhatsApp chat (or to a number you type).
 */
class MemeStickerActivity : DarkUi() {
    private val REQ_PHOTO = 41
    private val REQ_AUDIO = 42
    private val REQ_MIC = 43
    private val MAX_REC_MS = 10_000
    private val MAX_AUDIO_BYTES = 2_500_000

    private var photo: Bitmap? = null
    private var sticker: Bitmap? = null
    private var audioBytes: ByteArray? = null
    private var audioName = ""

    private var recorder: MediaRecorder? = null
    private var recFile: File? = null
    private var recStart = 0L
    private var player: MediaPlayer? = null
    private val ui = Handler(Looper.getMainLooper())

    private lateinit var preview: ImageView
    private lateinit var hint: TextView
    private lateinit var topText: android.widget.EditText
    private lateinit var bottomText: android.widget.EditText
    private lateinit var recBtn: TextView
    private lateinit var playBtn: TextView
    private lateinit var removeBtn: TextView
    private lateinit var voiceInfo: TextView
    private lateinit var toNum: android.widget.EditText
    private lateinit var sendBtn: TextView
    private lateinit var openWa: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Meme sticker")
        build()
    }

    private fun build() {
        content.addView(tv("Make a sticker with your own voice. Pick a photo, add funny text, record a voice and send it to WhatsApp.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())

        // ---------- photo ----------
        content.addView(section("1. Photo"))
        val box = FrameLayout(this).apply { background = shape(cCard, 18) }
        preview = ImageView(this).apply { scaleType = ImageView.ScaleType.FIT_CENTER; setPadding(px(18), px(18), px(18), px(18)) }
        hint = tv("🖼️\nTap to pick a photo", 15f, cSub, true).apply { gravity = Gravity.CENTER }
        box.addView(preview, FrameLayout.LayoutParams(-1, -1))
        box.addView(hint, FrameLayout.LayoutParams(-1, -1))
        box.setOnClickListener { pickPhoto() }
        val side = resources.displayMetrics.widthPixels - px(32)
        content.addView(box, LinearLayout.LayoutParams(-1, side).apply { topMargin = px(0) })
        content.addView(btn("Choose from gallery", 1) { pickPhoto() }, lp(10))

        // ---------- meme text ----------
        content.addView(section("2. Meme text (optional)"))
        topText = input("Top text")
        bottomText = input("Bottom text")
        val watcher = object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: Editable?) { render() }
        }
        topText.addTextChangedListener(watcher)
        bottomText.addTextChangedListener(watcher)
        content.addView(card().apply {
            addView(topText, lp())
            addView(bottomText, lp(10))
        }, lp())

        // ---------- voice ----------
        content.addView(section("3. Voice"))
        voiceInfo = tv("Record up to 10 seconds, or pick a sound from your phone.", 13f, cSub)
        recBtn = btn("🎙️  Record voice", 0) { if (recorder == null) startRec() else stopRec() }
        playBtn = btn("▶  Play", 1) { play() }
        removeBtn = btn("Remove", 2) { clearAudio() }
        content.addView(card().apply {
            addView(voiceInfo, lp())
            addView(recBtn, lp(12))
            addView(btn("🎵  Pick a sound file", 1) { pickAudio() }, lp(10))
            addView(LinearLayout(this@MemeStickerActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                addView(playBtn, LinearLayout.LayoutParams(0, -2, 1f))
                addView(View(this@MemeStickerActivity), LinearLayout.LayoutParams(px(10), 1))
                addView(removeBtn, LinearLayout.LayoutParams(0, -2, 1f))
            }, lp(10))
        }, lp())

        // ---------- send ----------
        content.addView(section("4. Send to WhatsApp"))
        toNum = input("Friend's number (leave empty = your own chat)", phone = true)
        sendBtn = btn("Send sticker", 0) { send() }
        openWa = btn("Open WhatsApp", 1) { openWhatsApp() }
        content.addView(card().apply {
            addView(toNum, lp())
            addView(sendBtn, lp(12))
            addView(openWa, lp(10))
            addView(tv("💾 To keep it: in WhatsApp, press the sticker and tap ⭐ Add to favourites. The voice comes as a reply right under the sticker.", 12f, cSub).apply {
                setPadding(px(4), px(12), px(4), 0)
            }, lp())
        }, lp())

        refreshVoice()
        openWa.gone()
    }

    // ================= photo =================
    private fun pickPhoto() {
        try {
            startActivityForResult(Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE), REQ_PHOTO)
        } catch (e: Exception) { toast("No gallery app found") }
    }

    private fun loadPhoto(uri: Uri) {
        thread {
            val bmp = try {
                val src = ImageDecoder.createSource(contentResolver, uri)
                ImageDecoder.decodeBitmap(src) { dec, info, _ ->
                    dec.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    val w = info.size.width; val h = info.size.height
                    val big = maxOf(w, h)
                    if (big > 1024) { val k = 1024f / big; dec.setTargetSize((w * k).toInt().coerceAtLeast(1), (h * k).toInt().coerceAtLeast(1)) }
                }
            } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (bmp == null) { toast("Could not open that photo"); return@runOnUiThread }
                photo = bmp
                hint.gone()
                render()
            }
        }
    }

    /** 512x512 sticker: the photo fitted in the middle (see-through around it) + meme text. */
    private fun render() {
        val p = photo ?: return
        val size = 512
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(out)
        val k = minOf(size.toFloat() / p.width, size.toFloat() / p.height)
        val w = p.width * k; val h = p.height * k
        val dst = RectF((size - w) / 2f, (size - h) / 2f, (size + w) / 2f, (size + h) / 2f)
        c.drawBitmap(p, Rect(0, 0, p.width, p.height), dst, Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
        drawMemeText(c, topText.text.toString(), size, true)
        drawMemeText(c, bottomText.text.toString(), size, false)
        sticker = out
        preview.setImageBitmap(out)
    }

    private fun drawMemeText(c: Canvas, raw: String, size: Int, top: Boolean) {
        val text = raw.trim().uppercase()
        if (text.isEmpty()) return
        val face = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = face; color = Color.WHITE; textAlign = Paint.Align.CENTER }
        val stroke = Paint(fill).apply { color = Color.BLACK; style = Paint.Style.STROKE; strokeJoin = Paint.Join.ROUND }
        val maxW = size - 24f

        // split into lines (max 3) and shrink the text until it fits
        var ts = 64f
        var lines: List<String> = emptyList()
        while (true) {
            fill.textSize = ts
            lines = wrap(text, fill, maxW)
            if ((lines.size <= 3 && lines.all { fill.measureText(it) <= maxW }) || ts <= 22f) break
            ts -= 4f
        }
        stroke.textSize = ts
        stroke.strokeWidth = ts / 7f
        val lineH = ts * 1.08f
        val total = lineH * lines.size
        var y = if (top) 14f + ts else size - 14f - total + ts
        for (l in lines.take(3)) {
            c.drawText(l, size / 2f, y, stroke)
            c.drawText(l, size / 2f, y, fill)
            y += lineH
        }
    }

    private fun wrap(text: String, p: Paint, maxW: Float): List<String> {
        val out = mutableListOf<String>()
        var line = ""
        for (word in text.split(Regex("\\s+"))) {
            val tryLine = if (line.isEmpty()) word else "$line $word"
            if (p.measureText(tryLine) <= maxW || line.isEmpty()) line = tryLine
            else { out.add(line); line = word }
        }
        if (line.isNotEmpty()) out.add(line)
        return out
    }

    /** WhatsApp stickers must be webp, 512x512, under 100 KB. */
    private fun stickerWebp(): ByteArray? {
        val b = sticker ?: return null
        @Suppress("DEPRECATION")
        val fmt = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
        var q = 85
        while (true) {
            val bos = ByteArrayOutputStream()
            b.compress(fmt, q, bos)
            val bytes = bos.toByteArray()
            if (bytes.size < 95_000 || q <= 20) return bytes
            q -= 10
        }
    }

    // ================= voice =================
    private fun startRec() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_MIC)
            return
        }
        stopPlay()
        val f = File(cacheDir, "meme-voice.ogg").apply { delete() }
        try {
            @Suppress("DEPRECATION")
            val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else MediaRecorder()
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.OGG)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.OPUS)
            r.setAudioSamplingRate(48000)
            r.setAudioEncodingBitRate(48000)
            r.setAudioChannels(1)
            r.setMaxDuration(MAX_REC_MS)
            r.setOutputFile(f.absolutePath)
            r.setOnInfoListener { _, what, _ ->
                if (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED) runOnUiThread { stopRec() }
            }
            r.prepare()
            r.start()
            recorder = r
            recFile = f
            recStart = System.currentTimeMillis()
            audioBytes = null
            tick()
        } catch (e: Exception) {
            recorder = null
            toast("Could not start the microphone")
        }
        refreshVoice()
    }

    private fun tick() {
        if (recorder == null || !alive) return
        val s = ((System.currentTimeMillis() - recStart) / 1000).toInt()
        recBtn.text = "⏹  Stop  (${s}s / 10s)"
        ui.postDelayed({ tick() }, 250)
    }

    private fun stopRec() {
        val r = recorder ?: return
        recorder = null
        val ms = System.currentTimeMillis() - recStart
        try { r.stop() } catch (e: Exception) { }
        try { r.release() } catch (e: Exception) { }
        val f = recFile
        if (f != null && f.exists() && f.length() > 0 && ms > 500) {
            audioBytes = f.readBytes()
            audioName = "Your voice · ${(ms.coerceAtMost(MAX_REC_MS.toLong()) / 1000).coerceAtLeast(1)}s"
        } else toast("Too short, hold on a little longer")
        refreshVoice()
    }

    private fun pickAudio() {
        try {
            startActivityForResult(Intent(Intent.ACTION_GET_CONTENT).setType("audio/*").addCategory(Intent.CATEGORY_OPENABLE), REQ_AUDIO)
        } catch (e: Exception) { toast("No file app found") }
    }

    private fun loadAudio(uri: Uri) {
        thread {
            val bytes = try {
                contentResolver.openInputStream(uri)?.use { ins ->
                    val bos = ByteArrayOutputStream()
                    val buf = ByteArray(16 * 1024)
                    while (true) {
                        val n = ins.read(buf)
                        if (n < 0) break
                        bos.write(buf, 0, n)
                        if (bos.size() > MAX_AUDIO_BYTES) return@use null
                    }
                    bos.toByteArray()
                }
            } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (bytes == null) { toast("Sound file is too big (max 2.5 MB) or could not be opened"); return@runOnUiThread }
                stopPlay()
                audioBytes = bytes
                audioName = "🎵 Sound file (first 10 seconds are used)"
                recFile = File(cacheDir, "meme-picked").apply { writeBytes(bytes) }
                refreshVoice()
            }
        }
    }

    private fun play() {
        val f = recFile ?: return
        if (player != null) { stopPlay(); return }
        try {
            player = MediaPlayer().apply {
                setDataSource(f.absolutePath)
                setOnCompletionListener { stopPlay() }
                prepare(); start()
            }
            playBtn.text = "⏸  Stop"
        } catch (e: Exception) { stopPlay(); toast("Could not play this sound") }
    }

    private fun stopPlay() {
        try { player?.stop() } catch (e: Exception) { }
        try { player?.release() } catch (e: Exception) { }
        player = null
        if (::playBtn.isInitialized) playBtn.text = "▶  Play"
    }

    private fun clearAudio() {
        stopPlay()
        audioBytes = null
        audioName = ""
        refreshVoice()
    }

    private fun refreshVoice() {
        val has = audioBytes != null
        if (recorder == null) recBtn.text = if (has) "🎙️  Record again" else "🎙️  Record voice"
        voiceInfo.text = if (has) "✅ $audioName" else "Record up to 10 seconds, or pick a sound from your phone."
        voiceInfo.setTextColor(if (has) cWa else cSub)
        playBtn.visibility = if (has) View.VISIBLE else View.GONE
        removeBtn.visibility = if (has) View.VISIBLE else View.GONE
        (playBtn.parent as? View)?.visibility = if (has) View.VISIBLE else View.GONE
    }

    // ================= send =================
    private fun send() {
        if (sticker == null) { toast("Pick a photo first"); return }
        if (recorder != null) stopRec()
        if (!Bot.confirmed(this)) { toast("Link your WhatsApp bot first"); return }
        val raw = toNum.text.toString().trim()
        val to = if (raw.isEmpty()) "" else cleanNumber(raw)
        if (raw.isNotEmpty() && to.length !in 9..15) { toast("Check the number"); return }
        val webp = stickerWebp() ?: return
        val audio = audioBytes
        if (audio == null) toast("No voice added — sending the sticker only")
        sendBtn.isEnabled = false
        sendBtn.text = "Sending…"
        thread {
            val r = try {
                Bot.meme(this, Base64.encodeToString(webp, Base64.NO_WRAP),
                    audio?.let { Base64.encodeToString(it, Base64.NO_WRAP) }, to)
            } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                sendBtn.isEnabled = true
                sendBtn.text = "Send sticker"
                when {
                    r == null -> toast("Server error. Please try again in a moment.")
                    r.ok -> {
                        toast(if (to.isEmpty()) "Sent to your own WhatsApp chat ✅" else "Sent ✅")
                        lastTo = to
                        openWa.visibility = View.VISIBLE
                    }
                    else -> toast(r.message("Could not send. Please try again."))
                }
            }
        }
    }

    private var lastTo = ""
    private fun openWhatsApp() {
        val n = lastTo.ifEmpty { Bot.number(this) }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$n")).setPackage("com.whatsapp"))
        } catch (e: Exception) {
            try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$n"))) } catch (e2: Exception) { toast("WhatsApp is not installed") }
        }
    }

    // ================= results =================
    @Deprecated("simple picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data ?: return
        if (resultCode != RESULT_OK) return
        when (requestCode) {
            REQ_PHOTO -> loadPhoto(uri)
            REQ_AUDIO -> loadAudio(uri)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_MIC) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) startRec()
            else toast("Allow the microphone to record a voice")
        }
    }

    override fun onPause() {
        super.onPause()
        if (recorder != null) stopRec()
        stopPlay()
    }
}
