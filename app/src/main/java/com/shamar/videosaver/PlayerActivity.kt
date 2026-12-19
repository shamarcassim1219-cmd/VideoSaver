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
        val qu = intent.getStringArrayExtra("q_uris"); val qn = intent.getStringArrayExtra("q_names"); val qm = intent.getStringArrayExtra("q_mimes")
        if (qu != null && qn != null && qm != null && qu.size == qn.size && qu.size == qm.size)
            queue = qu.indices.map { MusicService.Track(qu[it], qn[it], qm[it]) }
        at = intent.getIntExtra("q_at", 0)
        // a song is already playing in the background: this video takes over
        MusicService.inst?.pause()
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
            if (queue.isNotEmpty()) addView(icon(R.drawable.ic_headphones) { toBackground() }, lp())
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
        p.onEnd = { playNext() }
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

    private var queue: List<MusicService.Track> = emptyList()
    private var at = 0
    private var handedOff = false

    /** The video ended: the next file of the downloads list plays. */
    private fun playNext() {
        val n = queue.getOrNull(at + 1) ?: return
        if (n.mime.startsWith("audio/")) {
            MusicService.start(this, queue, at + 1)
            startActivity(Intent(this, MusicActivity::class.java))
        } else {
            startActivity(Intent(this, PlayerActivity::class.java)
                .putExtra("uri", n.uri).putExtra("name", n.name).putExtra("mime", n.mime)
                .putExtra("q_uris", queue.map { it.uri }.toTypedArray())
                .putExtra("q_names", queue.map { it.name }.toTypedArray())
                .putExtra("q_mimes", queue.map { it.mime }.toTypedArray())
                .putExtra("q_at", at + 1))
            overridePendingTransition(0, 0)
        }
        finish()
    }

    /** Keep listening with the screen off / in other apps: the sound goes on in the background player. */
    private fun toBackground() {
        if (queue.isEmpty() || handedOff) return
        handedOff = true
        val pos = player?.position ?: 0
        player?.release()
        MusicService.start(this, queue, at, pos)
        android.widget.Toast.makeText(this, "Playing in the background", android.widget.Toast.LENGTH_SHORT).show()
        finish()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // the Home button while a video plays: it goes on as sound
        if (player?.isPlaying == true && queue.isNotEmpty()) toBackground()
    }

    override fun onDestroy() {
        super.onDestroy()
        player?.release()
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
    }
}
