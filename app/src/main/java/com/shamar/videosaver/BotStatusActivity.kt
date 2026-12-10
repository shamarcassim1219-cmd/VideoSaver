package com.shamar.videosaver

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.concurrent.thread

/** Settings → Bots → WhatsApp Bot → Statuses: the statuses your contacts posted (last 24 hours), grouped by person. */
class BotStatusActivity : DarkUi() {
    private val h = Handler(Looper.getMainLooper())
    private val mediaDir by lazy { File(cacheDir, "botmedia").apply { mkdirs() } }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Statuses")
        load()
    }

    private fun load() {
        content.removeAllViews()
        content.addView(tv("Loading…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r = try { Bot.statuses(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    !r.ok -> message(r.message("Could not load the statuses."))
                    else -> show(r.json.optJSONArray("statuses") ?: JSONArray())
                }
            }
        }
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { load() }, lp(10))
    }

    private fun show(list: JSONArray) {
        content.removeAllViews()
        content.addView(tv("Statuses that reached your bot after it was linked. Each one stays for 24 hours.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())
        if (list.length() == 0) {
            content.addView(section("0 statuses"))
            content.addView(card().apply {
                addView(tv("No statuses yet. New ones show up here as your contacts post them.", 15f, cSub).apply { gravity = Gravity.CENTER })
            }, lp())
            content.addView(btn("Refresh", 1) { load() }, lp(14))
            return
        }
        // group by person, newest person first (the list is already newest first)
        val groups = LinkedHashMap<String, ArrayList<JSONObject>>()
        for (i in 0 until list.length()) {
            val s = list.optJSONObject(i) ?: continue
            groups.getOrPut(s.optString("jid")) { ArrayList() }.add(s)
        }
        content.addView(section("${list.length()} statuses from ${groups.size} people"))
        for ((index, items) in groups.values.withIndex()) content.addView(personCard(items, index < 60), lp(10))
        content.addView(btn("Refresh", 1) { load() }, lp(14))
    }

    private fun avatar(name: String, jid: String, loadPhoto: Boolean) = FrameLayout(this).apply {
        background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#3A3A3C")); setStroke(px(2), cWa) }
        clipToOutline = true
        outlineProvider = ViewOutlineProvider.BACKGROUND
        addView(TextView(this@BotStatusActivity).apply {
            text = name.firstOrNull { it.isLetter() }?.uppercase() ?: "👤"
            setTextColor(Color.WHITE); textSize = 16f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
        }, FrameLayout.LayoutParams(-1, -1))
        if (loadPhoto && (jid.endsWith("@s.whatsapp.net") || jid.endsWith("@lid"))) addView(ImageView(this@BotStatusActivity).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            Avatars.loadContact(this@BotStatusActivity, jid, this)
        }, FrameLayout.LayoutParams(-1, -1))
    }

    private fun personCard(items: List<JSONObject>, loadPhoto: Boolean): View {
        val first = items[0]
        val name = first.optString("name").ifEmpty { "Unknown" }
        return card(14).apply {
            addView(LinearLayout(this@BotStatusActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(avatar(name, first.optString("jid"), loadPhoto), LinearLayout.LayoutParams(px(44), px(44)))
                addView(LinearLayout(this@BotStatusActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(px(12), 0, 0, 0)
                    addView(tv(name, 15f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
                    addView(tv("${items.size} status" + (if (items.size > 1) "es" else "") + "  •  " + fmtTime(first.optLong("at")), 12f, cSub))
                }, LinearLayout.LayoutParams(0, -2, 1f))
            })
            for (s in items) addView(statusItem(s), lp(12))
        }
    }

    private fun statusItem(s: JSONObject): View {
        val id = s.optString("id")
        val kind = s.optString("kind")
        val text = s.optString("text")
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(cCard2, 12)
            setPadding(px(10), px(10), px(10), px(10))
            addView(tv(fmtTime(s.optLong("at")), 11f, cSub))
            when (kind) {
                // Do not fetch status media while merely scrolling the list. The user chooses when to view it.
                "image" -> addView(openButton("📷  View photo", id, "jpg", "image/jpeg"), lp(8))
                "video" -> addView(openButton("🎥  Play video", id, "mp4", "video/mp4"), lp(8))
                "audio" -> addView(openButton("🎤  Play voice", id, "ogg", "audio/ogg"), lp(8))
                "sticker" -> addView(tv("🖼️ Sticker", 14f, cText), lp(6))
                "document" -> addView(tv("📄 File", 14f, cText), lp(6))
            }
            if (text.isNotEmpty()) addView(tv(text, 14f, cText).apply { setPadding(0, px(8), 0, 0) })
            if (kind == "text" && text.isEmpty()) addView(tv("(text status)", 13f, cSub), lp(6))
        }
    }

    private fun fetch(id: String, ext: String, done: (File?) -> Unit) {
        val f = File(mediaDir, "st_" + id.filter { it.isLetterOrDigit() } + "." + ext)
        if (f.exists() && f.length() > 0) { done(f); return }
        thread {
            val bytes = try { Bot.media(this, id) } catch (e: Exception) { null }
            if (bytes != null && bytes.isNotEmpty()) f.writeBytes(bytes)
            h.post { if (!isFinishing) done(if (f.exists() && f.length() > 0) f else null) }
        }
    }

    private fun openButton(t: String, id: String, ext: String, mime: String) = btn(t, 1) { b ->
        if (mime.startsWith("audio/") && playingBtn === b) { stopAudio(); b.text = t; return@btn }
        b.text = "Loading…"
        fetch(id, ext) { f ->
            b.text = t
            if (f == null) { toast("No longer available"); return@fetch }
            when {
                mime.startsWith("image/") -> showPhoto(f)
                mime.startsWith("video/") -> playVideo(f, mime)
                mime.startsWith("audio/") -> playAudio(f, b, t)
                else -> openExternal(f, mime)
            }
        }
    }

    // ---- in-app viewing (no other app needed) ----
    private val pool = java.util.concurrent.Executors.newFixedThreadPool(2)
    private var audio: android.media.MediaPlayer? = null
    private var playingBtn: TextView? = null
    private var playingLabel = ""

    private fun decode(f: File, max: Int): Bitmap? = try {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.absolutePath, o)
        var sample = 1
        while (maxOf(o.outWidth, o.outHeight) / (sample * 2) >= max) sample *= 2
        BitmapFactory.decodeFile(f.absolutePath, BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (e: Exception) { null }

    /** Full screen photo inside the app, tap to close. */
    private fun showPhoto(f: File) {
        val d = android.app.Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val iv = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER; setBackgroundColor(Color.BLACK)
            setOnClickListener { d.dismiss() }
        }
        d.setContentView(iv)
        d.show()
        pool.execute {
            val bmp = decode(f, 2000)
            h.post { if (bmp != null) iv.setImageBitmap(bmp) else { d.dismiss(); toast("Can't open this photo") } }
        }
    }

    private fun playVideo(f: File, mime: String) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            startActivity(Intent(this, PlayerActivity::class.java)
                .putExtra("uri", uri.toString()).putExtra("name", "Status video").putExtra("mime", mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        } catch (e: Exception) { toast("Can't play this video") }
    }

    private fun playAudio(f: File, b: TextView, label: String) {
        stopAudio()
        try {
            audio = android.media.MediaPlayer().apply {
                setDataSource(f.absolutePath)
                setOnCompletionListener { stopAudio() }
                prepare(); start()
            }
            playingBtn = b; playingLabel = label
            b.text = "⏸  Stop"
        } catch (e: Exception) { stopAudio(); toast("Can't play this voice") }
    }

    private fun stopAudio() {
        try { audio?.stop() } catch (_: Exception) {}
        try { audio?.release() } catch (_: Exception) {}
        audio = null
        playingBtn?.text = playingLabel
        playingBtn = null
    }

    override fun onPause() { stopAudio(); super.onPause() }
    override fun onDestroy() { stopAudio(); super.onDestroy() }

    private fun openExternal(f: File, mime: String) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        } catch (e: Exception) { toast("No app can open this") }
    }
}
