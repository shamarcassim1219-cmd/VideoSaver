package com.shamar.videosaver

import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

/** In-app player for downloaded files: double tap +-10s, hold = 2x speed, full screen button. */
class PlayerActivity : AppCompatActivity() {
    private var player: PreviewPlayer? = null
    private var full = false
    private lateinit var topBar: LinearLayout
    private lateinit var root: LinearLayout

    private fun setFull(on: Boolean) {
        full = on
        topBar.visibility = if (on) View.GONE else View.VISIBLE
        requestedOrientation = if (on) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        val c = WindowInsetsControllerCompat(window, root)
        if (on) c.hide(WindowInsetsCompat.Type.systemBars()) else c.show(WindowInsetsCompat.Type.systemBars())
        player?.setFullscreenIcon(on)
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (full) setFull(false) else super.onBackPressed()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        val uriStr = intent.getStringExtra("uri")
        if (uriStr == null) {
            finish()
            return
        }
        val name = intent.getStringExtra("name") ?: ""
        val mime = intent.getStringExtra("mime") ?: "video/*"
        val uri = Uri.parse(uriStr)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        fun round(fill: Int) = GradientDrawable().apply {
            setColor(fill)
            cornerRadius = 12 * dp
        }
        fun icon(res: Int, onClick: () -> Unit) = ImageView(this).apply {
            setImageResource(res)
            scaleType = ImageView.ScaleType.CENTER
            background = round(Color.parseColor("#1D2924"))
            setOnClickListener { onClick() }
        }
        fun lp() = LinearLayout.LayoutParams(px(35), px(35)).apply { setMargins(px(4), 0, px(4), 0) }

        val title = TextView(this).apply {
            text = name
            textSize = 15f
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            setPadding(px(8), 0, px(8), 0)
        }
        val other = TextView(this).apply {
            text = "Other player"
            textSize = 12f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            background = round(Color.parseColor("#1D2924"))
            setPadding(px(10), 0, px(10), 0)
            setOnClickListener {
                try {
                    startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                } catch (e: Exception) {
                    Toast.makeText(this@PlayerActivity, "No other player found", Toast.LENGTH_LONG).show()
                }
            }
        }
        topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(8), px(8), px(8), px(8))
            addView(icon(R.drawable.ic_back) { finish() }, lp())
            addView(title, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(other, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, px(35)).apply {
                rightMargin = px(4)
            })
            addView(icon(R.drawable.ic_share) {
                val i = Intent(Intent.ACTION_SEND).setType(mime)
                    .putExtra(Intent.EXTRA_STREAM, uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                startActivity(Intent.createChooser(i, "Share"))
            }, lp())
        }
        val poster = ImageView(this).apply { setBackgroundColor(Color.BLACK) }
        val p = PreviewPlayer(this, uriStr, emptyMap(), poster) { setFull(!full) }
        p.loop = false
        player = p
        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.BLACK)
            addView(topBar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(p, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }
        setContentView(root)
    }

    override fun onDestroy() {
        super.onDestroy()
        player?.release()
    }
}
