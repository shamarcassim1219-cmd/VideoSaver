package com.shamar.videosaver

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import kotlin.concurrent.thread

/**
 * Now playing, Spotify style: big cover on a background that takes the cover's colour, seek bar,
 * shuffle / previous / play / next / repeat, and the "next in queue" cards (with the autoplay songs under their own heading).
 */
class MusicActivity : AppCompatActivity() {
    private val h = Handler(Looper.getMainLooper())
    private lateinit var page: ScrollView
    private lateinit var art: ImageView
    private lateinit var from: TextView
    private lateinit var title: TextView
    private lateinit var sub: TextView
    private lateinit var seek: SeekBar
    private lateinit var tNow: TextView
    private lateinit var tEnd: TextView
    private lateinit var status: TextView
    private lateinit var playBtn: ImageView
    private lateinit var shuffleBtn: ImageView
    private lateinit var repeatBtn: ImageView
    private lateinit var list: LinearLayout
    private var shownIndex = -1
    private var shownSize = -1
    private var shownPlaying: Boolean? = null
    private var dragging = false
    private var bgTop = Color.parseColor("#2A2A2A")
    private val cGreen = Color.parseColor("#1ED760")
    private val cSub = Color.parseColor("#B3B3B3")
    private val cBg = Color.parseColor("#121212")

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun time(ms: Int): String { val s = ms / 1000; return "%d:%02d".format(s / 60, s % 60) }
    private fun rounded(c: Int, r: Int) = GradientDrawable().apply { setColor(c); cornerRadius = px(r).toFloat() }

    private fun icon(res: Int, size: Int, onClick: () -> Unit) = ImageView(this).apply {
        setImageResource(res)
        scaleType = ImageView.ScaleType.CENTER_INSIDE
        setPadding(size / 5, size / 5, size / 5, size / 5)
        setOnClickListener { onClick() }
    }

    private fun setBackdrop(top: Int) {
        bgTop = top
        page.background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(top, cBg, cBg))
        window.statusBarColor = top
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (MusicGate.block(this)) return
        window.navigationBarColor = cBg
        val w = resources.displayMetrics.widthPixels - px(56)

        art = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = rounded(Color.parseColor("#2C2C2E"), 10)
            clipToOutline = true
            elevation = px(18).toFloat()
        }
        from = TextView(this).apply {
            textSize = 12f; setTextColor(Color.WHITE); gravity = Gravity.CENTER; setTypeface(typeface, Typeface.BOLD)
            maxLines = 1; ellipsize = TextUtils.TruncateAt.END
        }
        title = TextView(this).apply { textSize = 22f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); maxLines = 2; ellipsize = TextUtils.TruncateAt.END }
        sub = TextView(this).apply { textSize = 15f; setTextColor(cSub); maxLines = 1; ellipsize = TextUtils.TruncateAt.END }
        seek = SeekBar(this).apply {
            progressTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            progressBackgroundTintList = android.content.res.ColorStateList.valueOf(Color.parseColor("#66FFFFFF"))
            thumbTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            setPadding(px(14), 0, px(14), 0)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, user: Boolean) { if (user) tNow.text = time(p) }
                override fun onStartTrackingTouch(s: SeekBar?) { dragging = true }
                override fun onStopTrackingTouch(s: SeekBar?) { dragging = false; MusicService.inst?.seek(seek.progress) }
            })
        }
        tNow = TextView(this).apply { textSize = 12f; setTextColor(cSub) }
        tEnd = TextView(this).apply { textSize = 12f; setTextColor(cSub); gravity = Gravity.END }
        status = TextView(this).apply { textSize = 12f; setTextColor(cGreen); gravity = Gravity.CENTER; setPadding(0, px(6), 0, 0) }

        shuffleBtn = icon(R.drawable.ic_shuffle, px(52)) {
            MusicService.shuffle = !MusicService.shuffle; drawModes()
        }
        repeatBtn = icon(R.drawable.ic_repeat, px(52)) {
            MusicService.repeat = (MusicService.repeat + 1) % 3; drawModes()
        }
        playBtn = icon(R.drawable.ic_pause, px(72)) { MusicService.send(this, "toggle") }.apply {
            setColorFilter(Color.BLACK)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.WHITE) }
        }
        val prevBtn = icon(R.drawable.ic_prev, px(56)) { MusicService.send(this, "prev") }
        val nextBtn = icon(R.drawable.ic_next, px(56)) { MusicService.send(this, "next") }
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(28), px(8), px(28), px(32))
            addView(LinearLayout(this@MusicActivity).apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(icon(R.drawable.ic_chevron_down, px(44)) { finish() }.apply { setColorFilter(Color.WHITE) }, LinearLayout.LayoutParams(px(44), px(44)))
                addView(LinearLayout(this@MusicActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(TextView(this@MusicActivity).apply { text = "PLAYING FROM"; textSize = 10f; setTextColor(cSub); gravity = Gravity.CENTER; letterSpacing = 0.12f })
                    addView(from)
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(View(this@MusicActivity), LinearLayout.LayoutParams(px(44), px(44)))
            }, LinearLayout.LayoutParams(-1, -2).apply { leftMargin = -px(14); rightMargin = -px(14) })
            addView(art, LinearLayout.LayoutParams(w, w).apply { topMargin = px(26); bottomMargin = px(30); gravity = Gravity.CENTER_HORIZONTAL })
            addView(title)
            addView(sub, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(4); bottomMargin = px(14) })
            addView(seek, LinearLayout.LayoutParams(-1, -2).apply { leftMargin = -px(14); rightMargin = -px(14) })
            addView(LinearLayout(this@MusicActivity).apply {
                addView(tNow, LinearLayout.LayoutParams(0, -2, 1f)); addView(tEnd, LinearLayout.LayoutParams(0, -2, 1f))
            }, LinearLayout.LayoutParams(-1, -2).apply { setMargins(0, 0, 0, px(8)) })
            addView(LinearLayout(this@MusicActivity).apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(shuffleBtn, LinearLayout.LayoutParams(0, px(52), 1f))
                addView(prevBtn, LinearLayout.LayoutParams(0, px(56), 1f))
                addView(playBtn, LinearLayout.LayoutParams(px(72), px(72)))
                addView(nextBtn, LinearLayout.LayoutParams(0, px(56), 1f))
                addView(repeatBtn, LinearLayout.LayoutParams(0, px(52), 1f))
            }, LinearLayout.LayoutParams(-1, -2))
            addView(status, LinearLayout.LayoutParams(-1, -2))
            addView(list, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(18) })
        }
        page = ScrollView(this).apply { isVerticalScrollBarEnabled = false; addView(col) }
        setContentView(page)
        setBackdrop(bgTop)
        drawModes()
    }

    private fun drawModes() {
        shuffleBtn.setColorFilter(if (MusicService.shuffle) cGreen else Color.WHITE)
        repeatBtn.setImageResource(if (MusicService.repeat == 2) R.drawable.ic_repeat_one else R.drawable.ic_repeat)
        repeatBtn.setColorFilter(if (MusicService.repeat != 0) cGreen else Color.WHITE)
    }

    private val tick = object : Runnable {
        override fun run() {
            val s = MusicService.inst
            if (s == null) { finish(); return }
            if (shownIndex != MusicService.index) { shownIndex = MusicService.index; drawTrack() }
            if (shownSize != MusicService.queue.size) { shownSize = MusicService.queue.size; drawQueue() }
            val d = s.duration
            seek.max = if (d > 0) d else 1
            if (!dragging) { seek.progress = s.position; tNow.text = time(s.position) }
            tEnd.text = time(d)
            status.text = if (s.loading) "Getting the song…" else ""
            playBtn.setImageResource(if (s.playing) R.drawable.ic_pause else R.drawable.ic_play)
            if (shownPlaying != s.playing) {
                shownPlaying = s.playing
                val k = if (s.playing) 1f else 0.86f   // the cover sinks a little while paused
                art.animate().scaleX(k).scaleY(k).setDuration(220).start()
            }
            h.postDelayed(this, 500)
        }
    }

    private fun drawTrack() {
        val q = MusicService.queue
        val t = q.getOrNull(MusicService.index) ?: return
        title.text = t.title
        sub.text = if (t.artist.isNotEmpty()) t.artist else "${MusicService.index + 1} of ${q.size}"
        from.text = if (t.isYt) (if (t.auto) "Autoplay • more like this" else "YouTube") else "Your phone"
        art.setImageBitmap(null)
        if (t.isYt) {
            val key = t.ytUrl
            YtMusic.Art.into(art, t.thumb, big = true) { b ->
                if (MusicService.queue.getOrNull(MusicService.index)?.ytUrl == key) setBackdrop(YtMusic.tone(b))
            }
        } else {
            val u = t.uri
            thread {
                var b: Bitmap? = null
                val r = MediaMetadataRetriever()
                try {
                    r.setDataSource(this, Uri.parse(u))
                    val pic = r.embeddedPicture
                    b = if (pic != null) android.graphics.BitmapFactory.decodeByteArray(pic, 0, pic.size) else r.getFrameAtTime(2_000_000)
                } catch (e: Throwable) { } finally { try { r.release() } catch (e: Exception) { } }   // Throwable: also OutOfMemoryError
                val bm = b
                runOnUiThread {
                    if (MusicService.queue.getOrNull(MusicService.index)?.uri == u) {
                        art.setImageBitmap(bm)
                        setBackdrop(if (bm != null) YtMusic.tone(bm) else Color.parseColor("#2A2A2A"))
                    }
                }
            }
        }
        drawQueue()
    }

    /** The songs after this one as small cards; songs added by autoplay sit under their own heading. */
    private fun drawQueue() {
        val q = MusicService.queue
        list.removeAllViews()
        val start = MusicService.index + 1
        if (start >= q.size) {
            list.addView(TextView(this).apply {
                text = "More songs are on the way…"; textSize = 14f; setTextColor(cSub); setPadding(0, px(8), 0, px(8))
            })
            return
        }
        var autoHeader = false
        var first = true
        for (i in start until minOf(q.size, start + 40)) {
            val t = q[i]
            if (first && !t.auto) { list.addView(heading("Next in queue")); first = false }
            if (t.auto && !autoHeader) { list.addView(heading("Autoplay  •  more like this")); autoHeader = true; first = false }
            list.addView(card(t, i), LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
        }
    }

    private fun heading(t: String) = TextView(this).apply {
        text = t; textSize = 17f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); setPadding(0, px(14), 0, px(10))
    }

    private fun card(t: MusicService.Track, i: Int): View {
        val pic = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = rounded(Color.parseColor("#2C2C2E"), 8)
            clipToOutline = true
        }
        if (t.thumb.isNotEmpty()) YtMusic.Art.into(pic, t.thumb)
        return LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(Color.parseColor("#661E1E1E"), 12)
            setPadding(px(10), px(10), px(12), px(10))
            addView(pic, LinearLayout.LayoutParams(px(50), px(50)).apply { rightMargin = px(12) })
            addView(LinearLayout(this@MusicActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(TextView(this@MusicActivity).apply {
                    text = t.title; textSize = 15f; setTextColor(Color.WHITE); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                })
                if (t.artist.isNotEmpty()) addView(TextView(this@MusicActivity).apply {
                    text = t.artist; textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            if (t.secs > 0) addView(TextView(this@MusicActivity).apply { text = YtMusic.time(t.secs); textSize = 12f; setTextColor(cSub); setPadding(px(10), 0, 0, 0) })
            setOnClickListener { MusicService.inst?.jump(i) }
        }
    }

    override fun onResume() { super.onResume(); AppUpdater.check(this); shownIndex = -1; shownSize = -1; shownPlaying = null; h.post(tick) }
    override fun onPause() { h.removeCallbacks(tick); super.onPause() }
}
