package com.shamar.videosaver

import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity

/** Shown when Vidro is opened without internet. Opens the app by itself as soon as the phone is back online. */
class OfflineActivity : AppCompatActivity() {
    private var cb: ConnectivityManager.NetworkCallback? = null
    private lateinit var btn: TextView
    private lateinit var sub: TextView
    private var gone = false

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bg = Color.BLACK
        window.statusBarColor = bg
        window.navigationBarColor = bg

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(bg)
            setPadding(px(32), px(32), px(32), px(32))
        }
        val icon = TextView(this).apply {
            text = "📡"; textSize = 54f; gravity = Gravity.CENTER
        }
        val title = TextView(this).apply {
            text = "No internet connection"; textSize = 22f; gravity = Gravity.CENTER
            setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
        }
        sub = TextView(this).apply {
            text = "Vidro needs internet to open.\nTurn on mobile data or Wi-Fi."
            textSize = 15f; gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#8E8E93"))
            setLineSpacing(0f, 1.2f)
        }
        btn = TextView(this).apply {
            text = "Try again"; textSize = 16f; gravity = Gravity.CENTER
            setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
            background = GradientDrawable().apply { setColor(Color.parseColor("#34C759")); cornerRadius = px(14).toFloat() }
            setPadding(px(16), px(15), px(16), px(15))
            setOnClickListener { tryOpen(true) }
        }
        col.addView(icon)
        col.addView(title, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(18) })
        col.addView(sub, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
        col.addView(btn, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(34) })
        setContentView(col)

        // opens by itself when the internet comes back
        try {
            val cm = getSystemService(ConnectivityManager::class.java)
            val c = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) { runOnUiThread { tryOpen(false) } }
            }
            cm.registerDefaultNetworkCallback(c)
            cb = c
        } catch (e: Exception) { }
    }

    private fun tryOpen(tapped: Boolean) {
        if (gone || isFinishing) return
        if (!Err.online(this)) {
            if (tapped) sub.text = "Still no internet.\nTurn on mobile data or Wi-Fi."
            return
        }
        gone = true
        val next: Intent? = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra("next", Intent::class.java)
            else @Suppress("DEPRECATION") intent.getParcelableExtra("next")
        startActivity((next ?: Intent(this, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        finish()
    }

    override fun onDestroy() {
        cb?.let { try { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) } catch (e: Exception) { } }
        super.onDestroy()
    }
}
