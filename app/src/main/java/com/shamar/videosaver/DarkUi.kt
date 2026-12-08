package com.shamar.videosaver

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/** Black iOS-style screen with a back arrow and a title, shared by the bot tool screens. */
abstract class DarkUi : AppCompatActivity() {
    protected val cBg = Color.parseColor("#000000")
    protected val cCard = Color.parseColor("#1C1C1E")
    protected val cCard2 = Color.parseColor("#2C2C2E")
    protected val cLine = Color.parseColor("#2C2C2E")
    protected val cText = Color.WHITE
    protected val cSub = Color.parseColor("#8E8E93")
    protected val cWa = Color.parseColor("#25D366")
    protected val cOnWa = Color.parseColor("#04220F")
    protected val cRed = Color.parseColor("#FF453A")

    protected lateinit var content: LinearLayout
    @Volatile protected var alive = true

    protected fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    protected fun shape(fill: Int, r: Int, stroke: Int = 0) = GradientDrawable().apply {
        setColor(fill); cornerRadius = px(r).toFloat()
        if (stroke != 0) setStroke(px(1), stroke)
    }
    protected fun lp(top: Int = 0, w: Int = -1, h: Int = -2) = LinearLayout.LayoutParams(w, h).apply { topMargin = px(top) }
    protected fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }
    protected fun section(t: String) = tv(t.uppercase(), 12f, cSub, true).apply {
        letterSpacing = 0.08f
        setPadding(px(6), px(22), 0, px(8))
    }
    protected fun card(pad: Int = 16) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = shape(cCard, 18)
        setPadding(px(pad), px(pad), px(pad), px(pad))
    }
    /** kind 0 = green, 1 = grey, 2 = red */
    protected fun btn(t: String, kind: Int, onClick: (TextView) -> Unit): TextView {
        val fill = when (kind) { 0 -> cWa; 2 -> Color.parseColor("#3A1714"); else -> cCard2 }
        val fg = when (kind) { 0 -> cOnWa; 2 -> cRed; else -> cText }
        return tv(t, 15f, fg, true).apply {
            gravity = Gravity.CENTER
            background = shape(fill, 14)
            setPadding(px(14), px(13), px(14), px(13))
            setOnClickListener { onClick(this) }
        }
    }
    protected fun input(hintText: String, multi: Boolean = false, phone: Boolean = false) = EditText(this).apply {
        hint = hintText; textSize = 15f; setTextColor(cText); setHintTextColor(Color.parseColor("#636366"))
        background = shape(cCard2, 12)
        setPadding(px(14), px(12), px(14), px(12))
        inputType = when {
            phone -> InputType.TYPE_CLASS_PHONE
            multi -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            else -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
        }
        if (multi) { minLines = 2; maxLines = 6; gravity = Gravity.TOP or Gravity.START }
    }
    protected fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_SHORT).show()

    /** "071 234 5678" / "+94 71..." → "94712345678" (Sri Lanka by default). */
    protected fun cleanNumber(raw: String): String {
        var d = raw.filter { it.isDigit() }
        if (raw.trim().startsWith("+")) return d
        if (d.startsWith("00")) return d.drop(2)
        if (d.startsWith("0")) d = "94" + d.drop(1)
        else if (d.length == 9) d = "94$d"
        return d
    }

    protected fun fmtTime(ms: Long): String = SimpleDateFormat("EEE d MMM, h:mm a", Locale.ENGLISH).format(Date(ms))

    /** Date then time picker. Gives the chosen moment in ms. */
    protected fun pickTime(start: Long, done: (Long) -> Unit) {
        val cal = Calendar.getInstance().apply { timeInMillis = if (start > 0) start else System.currentTimeMillis() + 10 * 60_000 }
        DatePickerDialog(this, { _, y, m, d ->
            cal.set(y, m, d)
            TimePickerDialog(this, { _, h, min ->
                cal.set(Calendar.HOUR_OF_DAY, h); cal.set(Calendar.MINUTE, min); cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0)
                done(cal.timeInMillis)
            }, cal.get(Calendar.HOUR_OF_DAY), cal.get(Calendar.MINUTE), false).show()
        }, cal.get(Calendar.YEAR), cal.get(Calendar.MONTH), cal.get(Calendar.DAY_OF_MONTH)).apply {
            datePicker.minDate = System.currentTimeMillis() - 1000
        }.show()
    }

    protected fun setupScreen(title: String) {
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(16), px(4), px(16), px(40)) }
        val scroll = ScrollView(this).apply { addView(content, FrameLayout.LayoutParams(-1, -2)) }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(12), px(14), px(8))
            addView(tv("‹", 30f, cText, true).apply { setPadding(px(8), 0, px(14), px(4)); setOnClickListener { finish() } })
            addView(tv(title, 20f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(top, LinearLayout.LayoutParams(-1, -2))
            addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }

    override fun onDestroy() { alive = false; super.onDestroy() }

    protected fun View.gone() { visibility = View.GONE }
}
