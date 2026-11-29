package com.shamar.videosaver

import android.app.Activity
import android.app.Dialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.Window
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

/** Dark rounded confirm dialog that matches the rest of the app. */
fun Activity.darkConfirm(
    title: String,
    message: String,
    yesText: String,
    noText: String,
    danger: Boolean = true,
    onYes: () -> Unit
) {
    val dp = resources.displayMetrics.density
    fun px(v: Int) = (v * dp).toInt()
    fun bg(fill: Int, r: Float) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = r * dp
    }
    val d = Dialog(this)
    d.requestWindowFeature(Window.FEATURE_NO_TITLE)

    fun button(t: String, fill: Int, onTap: () -> Unit) = TextView(this).apply {
        text = t
        textSize = 15f
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        setTypeface(typeface, Typeface.BOLD)
        background = bg(fill, 12f)
        setOnClickListener { d.dismiss(); onTap() }
    }

    val titleTv = TextView(this).apply {
        text = title
        textSize = 19f
        setTextColor(Color.WHITE)
        setTypeface(typeface, Typeface.BOLD)
    }
    val msgTv = TextView(this).apply {
        text = message
        textSize = 14f
        setTextColor(Color.parseColor("#9AA3B2"))
        maxLines = 4
        ellipsize = android.text.TextUtils.TruncateAt.END
        setPadding(0, px(8), 0, px(20))
    }
    val row = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        addView(button(noText, Color.parseColor("#2A2F3A")) { },
            LinearLayout.LayoutParams(0, px(48), 1f).apply { rightMargin = px(8) })
        addView(button(yesText, Color.parseColor(if (danger) "#B91C1C" else "#3B82F6"), onYes),
            LinearLayout.LayoutParams(0, px(48), 1f))
    }
    val card = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = bg(Color.parseColor("#15181E"), 18f)
        setPadding(px(22), px(22), px(22), px(18))
        addView(titleTv)
        addView(msgTv)
        addView(row)
    }
    d.setContentView(card)
    d.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
    d.window?.setLayout((resources.displayMetrics.widthPixels * 0.88).toInt(), WindowManager.LayoutParams.WRAP_CONTENT)
    d.show()
}
