package com.shamar.videosaver

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.VideoView

/**
 * Small video player for the download page.
 *  - starts by itself
 *  - single tap: pause / play
 *  - double tap: right side +10s, left side -10s
 *  - hold the finger down: 2x speed while holding
 *  - bottom right button: full screen
 */
class PreviewPlayer(
    ctx: Context,
    private val url: String,
    private val headers: Map<String, String>,
    private val poster: ImageView,
    private val onFullscreenClick: () -> Unit
) : FrameLayout(ctx) {

    private val dp = resources.displayMetrics.density
    private fun px(v: Int) = (v * dp).toInt()
    private val h = Handler(Looper.getMainLooper())
    private val vv = VideoView(ctx)
    private val label = TextView(ctx)
    private val bar = ProgressBar(ctx, null, android.R.attr.progressBarStyleHorizontal)
    private val fsBtn = ImageView(ctx)
    private var mp: MediaPlayer? = null
    private var speeding = false
    private var released = false
    /** true = repeat the video (small preview), false = play once (full player) */
    var loop = true
    /** called when a video that does not repeat reaches its end */
    var onEnd: (() -> Unit)? = null
    val position: Int get() = try { vv.currentPosition } catch (e: Exception) { 0 }
    val isPlaying: Boolean get() = try { vv.isPlaying } catch (e: Exception) { false }

    /** called when the video could not be opened or played */
    var onFail: (() -> Unit)? = null

    private val hideLabel = Runnable { label.visibility = View.GONE }
    private val tick = object : Runnable {
        override fun run() {
            if (released) return
            try {
                val d = vv.duration
                if (d > 0) bar.progress = (vv.currentPosition.toLong() * 1000 / d).toInt()
            } catch (e: Exception) {
            }
            h.postDelayed(this, 300)
        }
    }

    init {
        setBackgroundColor(Color.BLACK)
        addView(vv, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT, Gravity.CENTER))
        // the preview picture stays on top until the first video frame is drawn
        (poster.parent as? FrameLayout)?.removeView(poster)
        addView(poster, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))

        // touch layer
        val touch = View(ctx)
        addView(touch, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))

        label.apply {
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            setPadding(px(16), px(8), px(16), px(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#B3000000"))
                cornerRadius = 20 * dp
            }
            visibility = View.GONE
        }
        addView(label, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT, Gravity.CENTER))

        bar.apply {
            max = 1000
            progressDrawable.setTint(Color.parseColor("#34C759"))
        }
        addView(bar, LayoutParams(LayoutParams.MATCH_PARENT, px(3), Gravity.BOTTOM))

        fsBtn.apply {
            setImageResource(R.drawable.ic_fullscreen)
            scaleType = ImageView.ScaleType.CENTER
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#99000000"))
                cornerRadius = 10 * dp
            }
            setOnClickListener { onFullscreenClick() }
        }
        addView(fsBtn, LayoutParams(px(38), px(38), Gravity.BOTTOM or Gravity.END).apply {
            setMargins(0, 0, px(10), px(12))
        })

        val gd = GestureDetector(ctx, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent) = true

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                try {
                    if (vv.isPlaying) { vv.pause(); say("Paused", 900) }
                    else { vv.start(); say("Playing", 600) }
                } catch (x: Exception) {
                }
                return true
            }

            override fun onDoubleTap(e: MotionEvent): Boolean {
                val fwd = e.x > width / 2f
                try {
                    val dur = vv.duration.coerceAtLeast(0)
                    val to = (vv.currentPosition + if (fwd) 10_000 else -10_000)
                        .coerceIn(0, if (dur > 0) dur else Int.MAX_VALUE)
                    vv.seekTo(to)
                    say(if (fwd) "+10 s" else "-10 s", 700)
                } catch (x: Exception) {
                }
                return true
            }

            override fun onLongPress(e: MotionEvent) {
                setSpeed(2f)
                speeding = true
                say("2x speed", 0)
            }
        })
        touch.setOnTouchListener { _, e ->
            gd.onTouchEvent(e)
            if ((e.action == MotionEvent.ACTION_UP || e.action == MotionEvent.ACTION_CANCEL) && speeding) {
                speeding = false
                setSpeed(1f)
                label.visibility = View.GONE
            }
            true
        }

        vv.setOnPreparedListener { m ->
            mp = m
            m.isLooping = loop
            vv.start()
            // some devices never send the "first frame" event
            h.postDelayed({ if (!released) poster.visibility = View.GONE }, 700)
        }
        vv.setOnCompletionListener { if (!loop) onEnd?.invoke() }
        vv.setOnInfoListener { _, what, _ ->
            if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) poster.visibility = View.GONE
            false
        }
        vv.setOnErrorListener { _, _, _ ->
            poster.visibility = View.VISIBLE
            say("Preview not available", 2000)
            onFail?.invoke()
            true
        }
        try {
            vv.setVideoURI(Uri.parse(url), headers)
        } catch (e: Exception) {
            say("Preview not available", 2000)
        }
        h.post(tick)
    }

    private fun say(t: String, ms: Long) {
        label.text = t
        label.visibility = View.VISIBLE
        h.removeCallbacks(hideLabel)
        if (ms > 0) h.postDelayed(hideLabel, ms)
    }

    private fun setSpeed(s: Float) {
        try {
            val m = mp ?: return
            if (!vv.isPlaying) vv.start()
            m.playbackParams = m.playbackParams.setSpeed(s)
        } catch (e: Exception) {
        }
    }

    /** For pages that have no full screen mode. */
    fun hideFullscreenButton() {
        fsBtn.visibility = View.GONE
    }

    fun setFullscreenIcon(on: Boolean) {
        fsBtn.setImageResource(if (on) R.drawable.ic_fullscreen_exit else R.drawable.ic_fullscreen)
    }

    fun release() {
        released = true
        h.removeCallbacksAndMessages(null)
        try { vv.stopPlayback() } catch (e: Exception) { }
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility != View.VISIBLE && !released) {
            try { vv.pause() } catch (e: Exception) { }
        }
    }
}
