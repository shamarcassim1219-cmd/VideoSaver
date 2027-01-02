package com.shamar.videosaver

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.SystemClock
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.graphics.PathParser

/** The look of Game Mode over a game: the same pearl on black as the app. */
object GameLook {
    const val BG = 0xF5141415.toInt()
    const val CARD = 0xFF29292C.toInt()
    const val PEARL = 0xFFEADCC6.toInt()
    const val INK = 0xFF221C14.toInt()
    const val TEXT = 0xFFFFFDF9.toInt()
    const val SUB = 0xFFB9B4AB.toInt()
    const val RED = 0xFFE0705F.toInt()
    val CROSS = intArrayOf(0xFF3CFF6B.toInt(), 0xFFFF4040.toInt(), 0xFF35D6FF.toInt(), 0xFFFFE23C.toInt(), 0xFFFF58D0.toInt(), Color.WHITE)

    fun dp(c: Context, v: Number) = (v.toFloat() * c.resources.displayMetrics.density + .5f).toInt()
    fun round(color: Int, r: Float) = GradientDrawable().apply { setColor(color); cornerRadius = r }
    fun pearl(r: Float) = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(0xFFFCF6EC.toInt(), 0xFFEBDDC5.toInt(), 0xFFD0BB94.toInt())).apply { cornerRadius = r }
    private var bold: Typeface? = null
    private var plain: Typeface? = null
    /** The letters of the app (they are in the APK as Flutter assets). */
    fun face(c: Context, b: Boolean): Typeface {
        fun get(n: String) = try { Typeface.createFromAsset(c.assets, "flutter_assets/assets/fonts/Poppins-$n.ttf") } catch (_: Exception) { if (b) Typeface.DEFAULT_BOLD else Typeface.DEFAULT }
        return if (b) bold ?: get("SemiBold").also { bold = it } else plain ?: get("Regular").also { plain = it }
    }
    fun words(c: Context, t: String, sp: Float, color: Int = TEXT, b: Boolean = false) = TextView(c).apply { text = t; textSize = sp; setTextColor(color); typeface = face(c, b); includeFontPadding = false }

    private val icons = mapOf(
        "record" to "M12,3a9,9 0 1,0 0.01,0z M12,8.5a3.5,3.5 0 1,0 0.01,0z",
        "shot" to "M6,7h12a3,3 0 0 1 3,3v7a3,3 0 0 1 -3,3h-12a3,3 0 0 1 -3,-3v-7a3,3 0 0 1 3,-3z M12,10a3.5,3.5 0 1,0 0.01,0z M9,7l1.5,-3h3l1.5,3",
        "silence" to "M6,16V11a6,6 0 0 1 9,-5.2 M18,10v6l2,2H8 M10,21h4 M4,4l16,16",
        "clean" to "M14,4l6,6 M11,7l6,6 M12,6l-8,8c2,1 2,3 2,6h9l7,-8z M9,20v-4 M12.500,20v-3",
        "cross" to "M12,4a8,8 0 1,0 0.01,0z M12,2v5 M12,17v5 M2,12h5 M17,12h5",
        "zoom" to "M10.500,4a6.500,6.500 0 1,0 0.01,0z M15.500,15.500l5,5 M10.500,7.500v6 M7.500,10.500h6",
        "macro" to "M9,11V5a2,2 0 0 1 4,0v6l5,1.500a2,2 0 0 1 1.500,2.300L18.500,21H10l-5,-6 1.500,-1.500L9,15 M4,7a7,7 0 0 1 3,-4",
        "combo" to "M5,6a2,2 0 1,0 0.01,0z M12,16a2,2 0 1,0 0.01,0z M19,4a2,2 0 1,0 0.01,0z M6,9.500l4.500,6.500 M13.500,16.500L18,8",
        "sound" to "M4,9v6h4l5,4V5L8,9z M17,8a6,6 0 0 1 0,8",
        "hz" to "M4,12a8,8 0 0 1 14,-5l2,2 M20,4v5h-5 M20,12a8,8 0 0 1 -14,5l-2,-2 M4,20v-5h5",
        "size" to "M5,5h14a2,2 0 0 1 2,2v8a2,2 0 0 1 -2,2H5a2,2 0 0 1 -2,-2V7a2,2 0 0 1 2,-2z M8,21h8",
        "dns" to "M12,3a9,9 0 1,0 0.01,0z M3,12h18 M12,3c3.500,3.500 3.500,14.500 0,18 M12,3c-3.500,3.500 -3.500,14.500 0,18",
        "rest" to "M12,5a8,8 0 1,0 0.01,0z M12,9v4l3,2 M9,2h6",
        "stats" to "M4,18a9,9 0 1 1 16,0 M12,14l4,-5",
        "end" to "M12,3v9 M6.500,7a8,8 0 1,0 11,0",
        "back" to "M15,5l-7,7l7,7", "plus" to "M12,5v14 M5,12h14", "ok" to "M5,12l5,5L20,7", "no" to "M6,6l12,12 M18,6L6,18",
        "heat" to "M14,14V5a2,2 0 1 0 -4,0v9a4,4 0 1 0 4,0z", "net" to "M4,9.500a12,12 0 0 1 16,0 M7,13a7.500,7.500 0 0 1 10,0 M10,16.400a3,3 0 0 1 4,0 M12,19.500h0.01", "lock" to "M7,11V8a5,5 0 0 1 10,0v3 M6,11h12v9H6z", "play" to "M7,4l13,8l-13,8z", "stop" to "M7,7h10v10H7z"
    )
    private val paths = HashMap<String, Path>()
    fun path(n: String): Path = paths.getOrPut(n) { PathParser.createPathFromPathData(icons[n] ?: icons["plus"]!!) ?: Path() }
}

/** One of the line icons. */
class GameIcon(c: Context, private var name: String, private var color: Int) : View(c) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND; strokeWidth = 1.9f }
    fun set(n: String, col: Int) { name = n; color = col; invalidate() }
    override fun onDraw(k: Canvas) { val s = minOf(width, height) / 24f; k.save(); k.scale(s, s); p.color = color; k.drawPath(GameLook.path(name), p); k.restore() }
}

/** A tool in the panel. */
@SuppressLint("ViewConstructor")
class GameTile(c: Context, icon: String, text: String, on: Boolean, locked: Boolean, tap: () -> Unit, hold: () -> Unit) : LinearLayout(c) {
    init {
        orientation = VERTICAL; gravity = Gravity.CENTER_HORIZONTAL
        val d = GameLook.dp(c, 1)
        val box = FrameLayout(c).apply {
            background = if (on) GameLook.pearl(19f * d) else GameLook.round(GameLook.CARD, 19f * d)
            addView(GameIcon(c, icon, if (on) GameLook.INK else if (locked) 0xFF8D8880.toInt() else GameLook.PEARL), FrameLayout.LayoutParams(24 * d, 24 * d, Gravity.CENTER))
            if (locked) addView(GameIcon(c, "lock", 0xFF8D8880.toInt()), FrameLayout.LayoutParams(11 * d, 11 * d, Gravity.TOP or Gravity.END).apply { setMargins(0, 7 * d, 7 * d, 0) })
        }
        addView(box, LayoutParams(50 * d, 50 * d))
        addView(GameLook.words(c, text, 10.5f, if (locked) 0xFF8D8880.toInt() else GameLook.TEXT).apply { gravity = Gravity.CENTER; maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(0, 5 * d, 0, 0) }, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        contentDescription = text
        isClickable = true
        setOnClickListener { tap() }
        setOnLongClickListener { hold(); true }
    }
}

/** The last answers of the network: the longer the line, the slower; red = nothing came back. */
class GameWave(c: Context) : View(c) {
    var l: List<Int> = emptyList(); set(v) { field = v; invalidate() }
    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    override fun onDraw(k: Canvas) {
        val n = 40; val w = width / n.toFloat(); val most = maxOf(120, l.maxOrNull() ?: 0).toFloat()
        for (i in 0 until n) {
            val v = l.getOrNull(l.size - n + i)
            val h = when { v == null -> w * .45f; v < 0 -> height.toFloat(); else -> (height * (v / most)).coerceIn(w * .7f, height.toFloat()) }
            p.color = when { v == null -> 0xFF3A3A3E.toInt(); v < 0 -> GameLook.RED; v > 180 -> 0xFFE0A15F.toInt(); else -> GameLook.PEARL }
            k.drawRoundRect(i * w + w * .18f, height - h, (i + 1) * w - w * .18f, height.toFloat(), w * .3f, w * .3f, p)
        }
    }
}

/** The sign in the middle of the screen. */
class GameCross(c: Context) : View(c) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND }
    var kind = 0; var color = Color.GREEN; var part = .5f
    override fun onDraw(k: Canvas) {
        val m = width / 2f; val r = m * (.35f + .6f * part); val t = (m * .07f).coerceAtLeast(2.5f)
        for (pass in 0..1) {   // a dark edge first, so that it is seen on every ground
            p.color = if (pass == 0) 0x99000000.toInt() else color; p.strokeWidth = if (pass == 0) t * 2f else t
            fun line(a: Float, b: Float, x: Float, y: Float) = k.drawLine(m + a, m + b, m + x, m + y, p)
            fun dot(s: Float) { p.style = Paint.Style.FILL; k.drawCircle(m, m, if (pass == 0) s + t * .5f else s, p) }
            fun ring(s: Float) { p.style = Paint.Style.STROKE; k.drawCircle(m, m, s, p) }
            p.style = Paint.Style.STROKE
            when (kind) {
                0 -> { line(-r, 0f, -r * .35f, 0f); line(r, 0f, r * .35f, 0f); line(0f, -r, 0f, -r * .35f); line(0f, r, 0f, r * .35f) }
                1 -> dot(r * .22f)
                2 -> { ring(r * .8f); dot(r * .1f) }
                3 -> { line(-r, 0f, -r * .35f, 0f); line(r, 0f, r * .35f, 0f); line(0f, -r, 0f, -r * .35f); line(0f, r, 0f, r * .35f); dot(r * .09f) }
                4 -> { line(-r, 0f, -r * .35f, 0f); line(r, 0f, r * .35f, 0f); line(0f, r, 0f, r * .35f); dot(r * .09f) }
                else -> { line(-r * .6f, -r * .6f, -r * .22f, -r * .22f); line(r * .6f, r * .6f, r * .22f, r * .22f); line(-r * .6f, r * .6f, -r * .22f, r * .22f); line(r * .6f, -r * .6f, r * .22f, -r * .22f) }
            }
        }
    }
}

/** The round button that opens the panel, and the smaller ones of the macros. Can be moved with the finger. */
@SuppressLint("ViewConstructor")
class GameBall(c: Context, var label: String, private val light: Boolean, private val move: (Int, Int, Boolean) -> Unit, private val tap: () -> Unit, private val free: Boolean) : View(c) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    private var x0 = 0f; private var y0 = 0f; private var at = 0L; private var going = false
    var live = false; set(v) { field = v; invalidate() }
    override fun onDraw(k: Canvas) {
        val m = width / 2f
        if (light || live) { p.shader = LinearGradient(0f, 0f, width.toFloat(), height.toFloat(), 0xFFFCF6EC.toInt(), 0xFFCDB78F.toInt(), Shader.TileMode.CLAMP) } else { p.shader = null; p.color = 0xB3141415.toInt() }
        p.style = Paint.Style.FILL; k.drawCircle(m, m, m * .94f, p); p.shader = null
        p.style = Paint.Style.STROKE; p.strokeWidth = m * .07f; p.color = if (light || live) 0x40221C14 else GameLook.PEARL; k.drawCircle(m, m, m * .9f, p)
        p.style = Paint.Style.FILL; p.color = if (light || live) GameLook.INK else GameLook.PEARL; p.typeface = GameLook.face(context, true); p.textAlign = Paint.Align.CENTER; p.textSize = m * (if (label.length > 2) .62f else .95f)
        k.drawText(label, m, m - (p.ascent() + p.descent()) / 2, p)
    }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> { x0 = e.rawX; y0 = e.rawY; at = SystemClock.uptimeMillis(); going = false; alpha = .8f }
            MotionEvent.ACTION_MOVE -> {
                val far = Math.hypot((e.rawX - x0).toDouble(), (e.rawY - y0).toDouble()) > GameLook.dp(context, 9)
                // the small ones only move after they were held, so that a quick tap in the game never pushes them away
                if (!going && far && (free || SystemClock.uptimeMillis() - at > 350)) going = true
                if (going) { val dx = (e.rawX - x0).toInt(); val dy = (e.rawY - y0).toInt(); move(dx, dy, false); x0 += dx; y0 += dy }
            }
            MotionEvent.ACTION_UP -> { alpha = 1f; if (going) move(0, 0, true) else { performClick(); tap() } }
            MotionEvent.ACTION_CANCEL -> { alpha = 1f; if (going) move(0, 0, true) }
        }
        return true
    }
    override fun performClick(): Boolean { super.performClick(); return true }
}

/** The whole screen while a macro is made: places are tapped one after the other, and can be moved. */
@SuppressLint("ViewConstructor")
class GamePoints(c: Context, private val changed: () -> Unit) : View(c) {
    val l = ArrayList<FloatArray>()
    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    private var held = -1
    private val r = GameLook.dp(c, 21).toFloat()
    override fun onDraw(k: Canvas) {
        k.drawColor(0x70000000)
        p.strokeWidth = r * .09f; p.color = 0x88EADCC6.toInt(); p.style = Paint.Style.STROKE
        for (i in 1 until l.size) k.drawLine(l[i - 1][0], l[i - 1][1], l[i][0], l[i][1], p)
        for ((i, a) in l.withIndex()) {
            p.style = Paint.Style.FILL; p.color = GameLook.PEARL; k.drawCircle(a[0], a[1], r, p)
            p.color = GameLook.INK; p.textSize = r; p.typeface = GameLook.face(context, true); p.textAlign = Paint.Align.CENTER; k.drawText("${i + 1}", a[0], a[1] - (p.ascent() + p.descent()) / 2, p)
        }
    }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> { held = l.indexOfLast { Math.hypot((it[0] - e.x).toDouble(), (it[1] - e.y).toDouble()) < r * 1.2 }; if (held < 0 && l.size < 12) { l.add(floatArrayOf(e.x, e.y)); held = l.size - 1 } }
            MotionEvent.ACTION_MOVE -> if (held >= 0) { l[held][0] = e.x; l[held][1] = e.y }
            MotionEvent.ACTION_UP -> changed()
        }
        invalidate()
        return true
    }
}

/** The whole screen while a combo is recorded: every finger with its time. */
@SuppressLint("ViewConstructor")
class GameTape(c: Context, private val first: () -> Unit) : View(c) {
    val ev = ArrayList<FloatArray>()   // ms, act, finger, x, y
    private var t0 = 0L
    private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = GameLook.PEARL; strokeWidth = GameLook.dp(c, 4).toFloat(); strokeCap = Paint.Cap.ROUND; style = Paint.Style.STROKE }
    private val lines = HashMap<Int, Path>(); private val old = ArrayList<Path>(); private val last = HashMap<Int, Long>()
    val ms get() = if (t0 == 0L) 0L else SystemClock.uptimeMillis() - t0
    val length get() = (ev.lastOrNull()?.get(0) ?: 0f).toLong()
    override fun onDraw(k: Canvas) { k.drawColor(0x50000000); p.alpha = 120; old.forEach { k.drawPath(it, p) }; p.alpha = 255; lines.values.forEach { k.drawPath(it, p) } }
    private fun put(t: Long, act: Int, id: Int, x: Float, y: Float) { if (ev.size < 6000) ev.add(floatArrayOf((t - t0).toFloat(), act.toFloat(), id.toFloat(), x, y)) }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val i = e.actionIndex; val id = e.getPointerId(i)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> { if (t0 == 0L) { t0 = e.eventTime; first() }; if (id < 5) { put(e.eventTime, 0, id, e.getX(i), e.getY(i)); lines[id] = Path().apply { moveTo(e.getX(i), e.getY(i)); lineTo(e.getX(i) + .1f, e.getY(i)) } } }
            MotionEvent.ACTION_MOVE -> for (n in 0 until e.pointerCount) { val q = e.getPointerId(n); if (q < 5 && e.eventTime - (last[q] ?: 0L) >= 10) { last[q] = e.eventTime; put(e.eventTime, 2, q, e.getX(n), e.getY(n)); lines[q]?.lineTo(e.getX(n), e.getY(n)) } }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> if (id < 5) { put(e.eventTime, 1, id, e.getX(i), e.getY(i)); lines.remove(id)?.let { old.add(it) } }
            MotionEvent.ACTION_CANCEL -> { for (q in lines.keys.toList()) put(e.eventTime, 1, q, 0f, 0f); lines.clear() }
        }
        invalidate()
        return true
    }
}

/** A round frame around the enlarged picture. */
class GameLensRing(c: Context) : View(c) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = GameLook.PEARL }
    private val b = RectF()
    override fun onDraw(k: Canvas) { val w = GameLook.dp(context, 3).toFloat(); p.strokeWidth = w; b.set(w / 2, w / 2, width - w / 2, height - w / 2); k.drawOval(b, p); p.strokeWidth = w / 3; val m = width / 2f; k.drawLine(m - w * 3, m, m + w * 3, m, p); k.drawLine(m, m - w * 3, m, m + w * 3, p) }
}
