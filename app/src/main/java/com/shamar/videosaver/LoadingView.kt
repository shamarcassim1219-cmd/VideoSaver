package com.shamar.videosaver

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.view.View
import android.view.animation.LinearInterpolator

/**
 * The "Looking for the video..." animation: two soft rings pulse outwards from a small play button,
 * and a bright dot travels around it. Draws itself, runs only while visible.
 */
class LoadingView(ctx: Context, private val color: Int) : View(ctx) {
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val tri = Path()
    private var t = 0f
    private val anim = ValueAnimator.ofFloat(0f, 1f).apply {
        duration = 1800
        repeatCount = ValueAnimator.INFINITE
        interpolator = LinearInterpolator()
        addUpdateListener { t = it.animatedValue as Float; invalidate() }
    }

    override fun onAttachedToWindow() { super.onAttachedToWindow(); if (visibility == VISIBLE) anim.start() }
    override fun onDetachedFromWindow() { anim.cancel(); super.onDetachedFromWindow() }
    override fun onVisibilityChanged(changed: View, v: Int) {
        super.onVisibilityChanged(changed, v)
        if (v == VISIBLE && isAttachedToWindow) { if (!anim.isStarted) anim.start() } else anim.cancel()
    }

    override fun onDraw(c: Canvas) {
        val cx = width / 2f
        val cy = height / 2f
        val r = minOf(width, height) / 2f
        val core = r * 0.34f
        

        // two rings growing outwards and fading
        for (k in 0..1) {
            val p = (t + k * 0.5f) % 1f
            ring.color = color
            ring.alpha = ((1f - p) * 150).toInt()
            ring.strokeWidth = r * 0.07f
            c.drawCircle(cx, cy, core + (r - core) * p, ring)
        }
        // play button in the middle (pulses a little)
        val s = 1f + 0.06f * Math.sin(t * 2 * Math.PI).toFloat()
        fill.color = color
        fill.alpha = 255
        c.drawCircle(cx, cy, core * s, fill)
        fill.color = 0xFFFFFFFF.toInt()
        val w = core * 0.5f
        tri.reset()
        tri.moveTo(cx - w * 0.4f, cy - w * 0.62f)
        tri.lineTo(cx - w * 0.4f, cy + w * 0.62f)
        tri.lineTo(cx + w * 0.75f, cy)
        tri.close()
        c.drawPath(tri, fill)
        // the travelling dot
        val ang = t * 2 * Math.PI
        val orbit = r * 0.9f
        fill.color = 0xFFFFFFFF.toInt()
        for (i in 0..4) {
            val aa = ang - i * 0.22
            fill.alpha = (255 - i * 50).coerceAtLeast(0)
            c.drawCircle(cx + (orbit * Math.cos(aa)).toFloat(), cy + (orbit * Math.sin(aa)).toFloat(), r * (0.075f - i * 0.011f), fill)
        }
    }

}
