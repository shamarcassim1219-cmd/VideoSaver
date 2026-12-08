package com.shamar.videosaver

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import kotlin.concurrent.thread

/** Now playing screen of the background player: picture, seek bar, previous / play / next and the list. */
class MusicActivity : AppCompatActivity() {
    private val h = Handler(Looper.getMainLooper())
    private lateinit var art: ImageView
    private lateinit var title: TextView
    private lateinit var sub: TextView
    private lateinit var seek: SeekBar
    private lateinit var tNow: TextView
    private lateinit var tEnd: TextView
    private lateinit var playBtn: ImageView
    private lateinit var list: LinearLayout
    private var shownIndex = -1
    private var dragging = false
    private val cGreen = Color.parseColor("#34C759")

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun time(ms: Int): String { val s = ms / 1000; return "%d:%02d".format(s / 60, s % 60) }

    private fun circle(res: Int, size: Int, fill: Int, onClick: () -> Unit) = ImageView(this).apply {
        setImageResource(res)
        scaleType = ImageView.ScaleType.CENTER_INSIDE
        setPadding(size / 4, size / 4, size / 4, size / 4)
        background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(fill) }
        setOnClickListener { onClick() }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = Color.BLACK
        window.navigationBarColor = Color.BLACK
        val w = resources.displayMetrics.widthPixels - px(48)
        art = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = GradientDrawable().apply { setColor(Color.parseColor("#1C1C1E")); cornerRadius = px(20).toFloat() }
            clipToOutline = true
        }
        title = TextView(this).apply { textSize = 20f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); maxLines = 2 }
        sub = TextView(this).apply { textSize = 14f; setTextColor(Color.parseColor("#8E8E93")) }
        seek = SeekBar(this).apply {
            progressTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            thumbTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, user: Boolean) { if (user) tNow.text = time(p) }
                override fun onStartTrackingTouch(s: SeekBar?) { dragging = true }
                override fun onStopTrackingTouch(s: SeekBar?) { dragging = false; MusicService.inst?.seek(seek.progress) }
            })
        }
        tNow = TextView(this).apply { textSize = 12f; setTextColor(Color.parseColor("#8E8E93")) }
        tEnd = TextView(this).apply { textSize = 12f; setTextColor(Color.parseColor("#8E8E93")); gravity = Gravity.END }
        playBtn = circle(R.drawable.ic_pause, px(72), Color.WHITE) { MusicService.send(this, "toggle") }
        playBtn.setColorFilter(Color.BLACK)
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(24), px(12), px(24), px(24))
            addView(LinearLayout(this@MusicActivity).apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(TextView(this@MusicActivity).apply {
                    text = "‹"; textSize = 32f; setTextColor(Color.WHITE); setPadding(0, 0, px(16), px(4)); setOnClickListener { finish() }
                })
                addView(TextView(this@MusicActivity).apply { text = "Now playing"; textSize = 15f; setTextColor(Color.parseColor("#8E8E93")) },
                    LinearLayout.LayoutParams(0, -2, 1f))
            })
            addView(art, LinearLayout.LayoutParams(w, w).apply { topMargin = px(10); bottomMargin = px(22) })
            addView(title)
            addView(sub, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(4); bottomMargin = px(14) })
            addView(seek, LinearLayout.LayoutParams(-1, -2))
            addView(LinearLayout(this@MusicActivity).apply {
                addView(tNow, LinearLayout.LayoutParams(0, -2, 1f)); addView(tEnd, LinearLayout.LayoutParams(0, -2, 1f))
            }, LinearLayout.LayoutParams(-1, -2).apply { setMargins(px(14), 0, px(14), px(18)) })
            addView(LinearLayout(this@MusicActivity).apply {
                gravity = Gravity.CENTER
                addView(circle(R.drawable.ic_prev, px(56), Color.parseColor("#1C1C1E")) { MusicService.send(this@MusicActivity, "prev") },
                    LinearLayout.LayoutParams(px(56), px(56)))
                addView(playBtn, LinearLayout.LayoutParams(px(72), px(72)).apply { setMargins(px(28), 0, px(28), 0) })
                addView(circle(R.drawable.ic_next, px(56), Color.parseColor("#1C1C1E")) { MusicService.send(this@MusicActivity, "next") },
                    LinearLayout.LayoutParams(px(56), px(56)))
            }, LinearLayout.LayoutParams(-1, -2))
            addView(TextView(this@MusicActivity).apply {
                text = "Up next"; textSize = 17f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); setPadding(0, px(28), 0, px(8))
            })
            addView(list)
        }
        setContentView(ScrollView(this).apply { setBackgroundColor(Color.BLACK); addView(col) })
    }

    private val tick = object : Runnable {
        override fun run() {
            val s = MusicService.inst
            if (s == null) { finish(); return }
            if (shownIndex != MusicService.index) { shownIndex = MusicService.index; drawTrack() }
            val d = s.duration
            seek.max = if (d > 0) d else 1
            if (!dragging) { seek.progress = s.position; tNow.text = time(s.position) }
            tEnd.text = time(d)
            playBtn.setImageResource(if (s.playing) R.drawable.ic_pause else R.drawable.ic_play)
            h.postDelayed(this, 500)
        }
    }

    private fun drawTrack() {
        val q = MusicService.queue
        val t = q.getOrNull(MusicService.index) ?: return
        title.text = t.name.substringBeforeLast('.')
        sub.text = "${MusicService.index + 1} of ${q.size}"
        art.setImageBitmap(null)
        val u = t.uri
        thread {
            var b: Bitmap? = null
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(this, Uri.parse(u))
                val pic = r.embeddedPicture
                b = if (pic != null) android.graphics.BitmapFactory.decodeByteArray(pic, 0, pic.size) else r.getFrameAtTime(2_000_000)
            } catch (e: Throwable) { } finally { try { r.release() } catch (e: Exception) { } }   // Throwable: also OutOfMemoryError
            runOnUiThread { if (MusicService.queue.getOrNull(MusicService.index)?.uri == u) art.setImageBitmap(b) }
        }
        list.removeAllViews()
        q.forEachIndexed { i, x ->
            list.addView(TextView(this).apply {
                text = (if (i == MusicService.index) "▶  " else "") + x.name.substringBeforeLast('.')
                textSize = 14f; maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                setTextColor(if (i == MusicService.index) cGreen else Color.WHITE)
                setPadding(0, px(10), 0, px(10))
                setOnClickListener { MusicService.inst?.jump(i) }
            })
        }
    }

    override fun onResume() { super.onResume(); AppUpdater.check(this); shownIndex = -1; h.post(tick) }
    override fun onPause() { h.removeCallbacks(tick); super.onPause() }
}
