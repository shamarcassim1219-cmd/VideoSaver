package com.shamar.videosaver

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import android.view.animation.AccelerateDecelerateInterpolator

/**
 * The loading page: the result page's own layout (picture, title, tags, quality rows, Download button)
 * drawn as grey boxes with a soft light band sliding across them. Nothing spins.
 */
class SkeletonView(ctx: Context, private val songs: Boolean = false) : View(ctx) {
    private val d = ctx.resources.displayMetrics.density
    private val base = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF1E2B24.toInt() }
    private val btn = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF2A4A3B.toInt() }
    private val glow = Paint(Paint.ANTI_ALIAS_FLAG)
    private val m = Matrix()
    private val all = Path()
    private val rect = RectF()
    private var t = 0f

    private val anim = ValueAnimator.ofFloat(0f, 1f).apply {
        duration = 1400
        repeatCount = ValueAnimator.INFINITE
        interpolator = AccelerateDecelerateInterpolator()
        addUpdateListener { t = it.animatedValue as Float; invalidate() }
    }

    private fun dp(v: Float) = v * d

    override fun onMeasure(w: Int, h: Int) {
        setMeasuredDimension(MeasureSpec.getSize(w), dp(if (songs) 8 * 72f + 8f else 536f).toInt())
    }

    override fun onAttachedToWindow() { super.onAttachedToWindow(); if (isShown) anim.start() }
    override fun onDetachedFromWindow() { anim.cancel(); super.onDetachedFromWindow() }
    override fun onVisibilityChanged(changed: View, v: Int) {
        super.onVisibilityChanged(changed, v)
        if (isShown) { if (!anim.isStarted) anim.start() } else anim.cancel()
    }

    private fun box(c: Canvas, x: Float, y: Float, w: Float, h: Float, r: Float, p: Paint) {
        rect.set(dp(x), dp(y), dp(x + w), dp(y + h))
        c.drawRoundRect(rect, dp(r), dp(r), p)
        all.addRoundRect(rect, dp(r), dp(r), Path.Direction.CW)
    }

    override fun onDraw(c: Canvas) {
        val full = width / d - 32f          // usable width in dp (16 dp each side)
        all.reset()
        if (songs) {
            // the song list: a round-cornered cover, a title line and a singer line, eight times
            for (i in 0 until 8) {
                val y = 8f + i * 72f
                box(c, 16f, y, 56f, 56f, 10f, base)
                box(c, 84f, y + 8f, full * (0.78f - (i % 3) * 0.1f), 15f, 6f, base)
                box(c, 84f, y + 32f, full * (0.45f - (i % 2) * 0.08f), 12f, 5f, base)
            }
        } else {
        box(c, 16f, 8f, full, 168f, 16f, base)                       // picture
        box(c, 16f, 192f, full * 0.85f, 16f, 6f, base)               // title, line 1
        box(c, 16f, 216f, full * 0.55f, 16f, 6f, base)               // title, line 2
        box(c, 16f, 246f, 70f, 24f, 12f, base)                       // tags
        box(c, 94f, 246f, 100f, 24f, 12f, base)
        box(c, 16f, 292f, 90f, 11f, 5f, base)                        // "SELECT QUALITY"
        box(c, 16f, 313f, full, 46f, 12f, base)                      // quality rows
        box(c, 16f, 367f, full, 46f, 12f, base)
        box(c, 16f, 421f, full, 46f, 12f, base)
        box(c, 16f, 483f, full, 45f, 14f, btn)                       // Download button
        }

        // the light band, only over the boxes
        val bw = width * 0.6f
        glow.shader = LinearGradient(0f, 0f, bw, 0f,
            intArrayOf(0x00FFFFFF, 0x18FFFFFF, 0x00FFFFFF), null, Shader.TileMode.CLAMP)
        m.setTranslate(-bw + (width + bw) * t, 0f)
        glow.shader.setLocalMatrix(m)
        c.save()
        c.clipPath(all)
        c.drawRect(0f, 0f, width.toFloat(), height.toFloat(), glow)
        c.restore()
    }
}
