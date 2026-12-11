package com.shamar.videosaver

import android.app.AlertDialog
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
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import android.widget.VideoView
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.concurrent.thread

/**
 * "Once view": every view-once photo / video / voice message that was sent to your linked WhatsApp.
 * The bot saves each one the moment it arrives, so you can open it here as many times as you like.
 * Open it with: startActivity(Intent(this, OnceViewActivity::class.java))
 */
class OnceViewActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#0B141A")
    private val cText = Color.parseColor("#E9EDEF")
    private val cSub = Color.parseColor("#8696A0")
    private val cWa = Color.parseColor("#25D366")
    private val cCard = Color.parseColor("#1F2C34")

    private val h = Handler(Looper.getMainLooper())
    private val dp get() = resources.displayMetrics.density
    private fun px(v: Int) = (v * dp).toInt()
    private lateinit var list: LinearLayout
    private lateinit var empty: TextView
    private val pool = java.util.concurrent.Executors.newFixedThreadPool(2)
    private val thumbs = android.util.LruCache<String, android.graphics.Bitmap>(60)
    private val dir by lazy { File(cacheDir, "once-view").apply { mkdirs() } }
    private var player: android.media.MediaPlayer? = null
    private var shown = ""

    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(cBg) }
        root.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(cCard); setPadding(px(6), px(10), px(14), px(10))
            addView(ImageView(this@OnceViewActivity).apply {
                setImageResource(R.drawable.ic_back); setColorFilter(cText)
                setPadding(px(8), px(8), px(8), px(8)); setOnClickListener { finish() }
            }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(ImageView(this@OnceViewActivity).apply { setImageResource(R.drawable.ic_once); setColorFilter(cWa) },
                LinearLayout.LayoutParams(px(24), px(24)).apply { leftMargin = px(6) })
            addView(TextView(this@OnceViewActivity).apply {
                text = "Once view"; textSize = 18f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(10), 0, 0, 0)
            }, LinearLayout.LayoutParams(0, -2, 1f))
        })
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(12), px(12), px(12), px(12)) }
        empty = TextView(this).apply {
            text = "No view-once messages saved yet.\nWhen someone sends you a view-once photo, video or voice, it appears here."
            textSize = 14f; setTextColor(cSub); gravity = Gravity.CENTER; setPadding(px(24), px(60), px(24), px(24)); visibility = View.GONE
        }
        root.addView(ScrollView(this).apply {
            isFillViewport = true
            addView(LinearLayout(this@OnceViewActivity).apply { orientation = LinearLayout.VERTICAL; addView(empty); addView(list) })
        }, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
    }

    override fun onResume() { super.onResume(); load(); h.postDelayed(tick, 6000) }
    override fun onPause() { super.onPause(); h.removeCallbacks(tick); stopAudio() }
    override fun onDestroy() { super.onDestroy(); pool.shutdown() }
    private val tick = object : Runnable { override fun run() { load(); h.postDelayed(this, 6000) } }

    private fun load() {
        thread {
            var arr: JSONArray? = null
            var err = ""
            try {
                val r = Bot.viewOnce(this)
                if (r.ok) arr = r.json.optJSONArray("items") else err = r.message("Could not load.")
            } catch (e: Exception) { err = "No connection." }
            h.post {
                if (isFinishing) return@post
                val a = arr
                if (a == null) { if (list.childCount == 0) { empty.text = err; empty.visibility = View.VISIBLE }; return@post }
                val sig = (0 until a.length()).joinToString(",") { a.getJSONObject(it).optString("id") }
                if (sig == shown) return@post   // nothing new: do not redraw
                shown = sig
                render(a)
            }
        }
    }

    private fun render(arr: JSONArray) {
        list.removeAllViews()
        empty.visibility = if (arr.length() == 0) View.VISIBLE else View.GONE
        for (i in 0 until arr.length()) list.addView(card(arr.getJSONObject(i)), LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
    }

    private fun card(e: JSONObject): View {
        val id = e.optString("id")
        val kind = e.optString("kind")
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply { setColor(cCard); cornerRadius = px(12).toFloat() }
            setPadding(px(10), px(10), px(10), px(10))
            setOnClickListener { open(e) }
            setOnLongClickListener { askDelete(id); true }
        }
        // thumbnail (photos show the picture, video / voice show an icon)
        val thumb = FrameLayout(this).apply {
            background = GradientDrawable().apply { setColor(Color.parseColor("#2A3942")); cornerRadius = px(8).toFloat() }
            clipToOutline = true; outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
        }
        val label = TextView(this).apply {
            text = when (kind) { "video" -> "▶"; "audio" -> "🎤"; else -> "…" }
            textSize = 24f; setTextColor(cText); gravity = Gravity.CENTER
        }
        thumb.addView(label, FrameLayout.LayoutParams(-1, -1))
        if (kind == "image") {
            val iv = ImageView(this).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
            thumb.addView(iv, FrameLayout.LayoutParams(-1, -1))
            val c = thumbs.get(id)
            if (c != null) { iv.setImageBitmap(c); label.visibility = View.GONE }
            else fetch(id, "jpg") { f ->
                if (f == null) { label.text = "✕"; return@fetch }
                pool.execute {
                    val b = decode(f, 300)
                    h.post { if (b != null) { thumbs.put(id, b); iv.setImageBitmap(b); label.visibility = View.GONE } else label.text = "✕" }
                }
            }
        }
        box.addView(thumb, LinearLayout.LayoutParams(px(76), px(76)))

        val name = e.optString("name").ifBlank { "Unknown" }
        val where = if (e.optBoolean("group")) "  ·  " + e.optString("chat") else ""
        val what = when (kind) { "video" -> "🎥 Video"; "audio" -> "🎤 Voice"; else -> "📷 Photo" } +
            (if (e.optInt("secs") > 0) "  %d:%02d".format(e.optInt("secs") / 60, e.optInt("secs") % 60) else "")
        box.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(px(12), 0, 0, 0)
            addView(TextView(this@OnceViewActivity).apply {
                text = name + where; textSize = 15f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
            })
            addView(TextView(this@OnceViewActivity).apply { text = "$what  ·  view once"; textSize = 13f; setTextColor(cWa) })
            val cap = e.optString("caption")
            if (cap.isNotBlank()) addView(TextView(this@OnceViewActivity).apply {
                text = cap; textSize = 13f; setTextColor(cText); maxLines = 2; ellipsize = android.text.TextUtils.TruncateAt.END
            })
            addView(TextView(this@OnceViewActivity).apply {
                text = DateUtils.getRelativeTimeSpanString(e.optLong("at"), System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS).toString()
                textSize = 12f; setTextColor(cSub)
            })
        }, LinearLayout.LayoutParams(0, -2, 1f))
        return box
    }

    /** Downloads once into the cache folder, then reuses the file. */
    private fun fetch(id: String, ext: String, done: (File?) -> Unit) {
        val f = File(dir, id.filter { it.isLetterOrDigit() } + "." + ext)
        if (f.exists() && f.length() > 0) { done(f); return }
        pool.execute {
            val bytes = try { Bot.viewOnceFile(this, id) } catch (e: Exception) { null }
            if (bytes != null && bytes.isNotEmpty()) f.writeBytes(bytes)
            h.post { if (!isFinishing) done(if (f.exists() && f.length() > 0) f else null) }
        }
    }

    private fun decode(f: File, max: Int): android.graphics.Bitmap? = try {
        val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeFile(f.absolutePath, o)
        var sample = 1
        while (maxOf(o.outWidth, o.outHeight) / (sample * 2) >= max) sample *= 2
        android.graphics.BitmapFactory.decodeFile(f.absolutePath, android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (e: Exception) { null }

    private fun open(e: JSONObject) {
        val id = e.optString("id")
        when (e.optString("kind")) {
            "image" -> fetch(id, "jpg") { f -> if (f == null) gone() else showPhoto(f) }
            "video" -> {
                Toast.makeText(this, "Loading…", Toast.LENGTH_SHORT).show()
                fetch(id, "mp4") { f -> if (f == null) gone() else showVideo(f) }
            }
            else -> fetch(id, "ogg") { f -> if (f == null) gone() else playAudio(f) }
        }
    }
    private fun gone() = Toast.makeText(this, "This file is no longer available", Toast.LENGTH_SHORT).show()

    private fun showPhoto(f: File) {
        val d = android.app.Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val iv = ImageView(this).apply { scaleType = ImageView.ScaleType.FIT_CENTER; setBackgroundColor(Color.BLACK); setOnClickListener { d.dismiss() } }
        d.setContentView(iv); d.show()
        pool.execute { val b = decode(f, 2000); h.post { if (b != null) iv.setImageBitmap(b) } }
    }

    private fun showVideo(f: File) {
        val d = android.app.Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val vv = VideoView(this)
        val mc = android.widget.MediaController(this).apply { setAnchorView(vv) }
        vv.setMediaController(mc)
        vv.setVideoPath(f.absolutePath)
        vv.setOnPreparedListener { it.isLooping = false; vv.start() }
        d.setContentView(FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(vv, FrameLayout.LayoutParams(-1, -1, Gravity.CENTER))
        })
        d.setOnDismissListener { vv.stopPlayback() }
        d.show()
    }

    private fun stopAudio() { try { player?.release() } catch (e: Exception) {}; player = null }
    private fun playAudio(f: File) {
        stopAudio()
        try {
            player = android.media.MediaPlayer().apply {
                setDataSource(f.absolutePath); prepare(); start()
                setOnCompletionListener { stopAudio() }
            }
            Toast.makeText(this, "Playing… (tap again to restart)", Toast.LENGTH_SHORT).show()
        } catch (e: Exception) { Toast.makeText(this, "Could not play this voice", Toast.LENGTH_SHORT).show() }
    }

    private fun askDelete(id: String) {
        AlertDialog.Builder(this).setTitle("Delete this saved message?")
            .setPositiveButton("Delete") { _, _ ->
                thread {
                    try { Bot.viewOnceDelete(this, id) } catch (e: Exception) {}
                    h.post { shown = ""; dir.listFiles()?.filter { it.name.startsWith(id.filter { c -> c.isLetterOrDigit() }) }?.forEach { it.delete() }; load() }
                }
            }.setNegativeButton("Cancel", null).show()
    }
}
