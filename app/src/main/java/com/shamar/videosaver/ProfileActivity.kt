package com.shamar.videosaver

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.util.LruCache
import android.animation.ValueAnimator
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.AbsListView
import android.widget.BaseAdapter
import android.widget.FrameLayout
import android.widget.GridView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.WindowCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.concurrent.thread

/**
 * A TikTok creator's profile: a grid of their videos. Tap one and it opens in the Paste screen
 * (preview, quality list, Download), exactly as if its link had been pasted.
 * Extras: "url" = profile link, "handle" = name without @, "name" = display name.
 */
class ProfileActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#101715")
    private val cCard = Color.parseColor("#1D2924")
    private val cAccent = Color.parseColor("#3D8062")
    private val cSub = Color.parseColor("#A3AEA5")

    private val dp by lazy { resources.displayMetrics.density }
    private fun px(v: Int) = (v * dp).toInt()
    private fun rounded(fill: Int, r: Float) = GradientDrawable().apply { setColor(fill); cornerRadius = r * dp }

    private val entries = ArrayList<YtDlp.Entry>()
    private val seen = HashSet<String>()
    private val pageSize = 24
    private var loading = false
    private var more = true
    private var failed = false

    private lateinit var grid: GridView
    private lateinit var adapter: Adapter
    private lateinit var msgBox: LinearLayout
    private lateinit var msgText: TextView
    private lateinit var footer: TextView
    private lateinit var profileUrl: String
    private lateinit var handle: String

    // thumbnails: a small memory cache + 4 loader threads
    private val cache = object : LruCache<String, Bitmap>(((Runtime.getRuntime().maxMemory() / 1024) / 8).toInt()) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount / 1024
    }
    private val pool = Executors.newFixedThreadPool(4)
    private val oembed = ConcurrentHashMap<String, String>()
    private var cellW = 0
    private var cellH = 0
    private var pulse: ValueAnimator? = null
    private var pulseAlpha = 1f

    /** One tile of the grid. A tile without a video yet is a pulsing grey placeholder. */
    private inner class Cell : FrameLayout(this@ProfileActivity) {
        var placeholder = false
        var key = ""
        val img = ImageView(this@ProfileActivity).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
        val views = TextView(this@ProfileActivity).apply {
            textSize = 11f
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            setShadowLayer(4f, 0f, 1f, Color.BLACK)
            setPadding(px(7), 0, px(7), px(6))
        }
        val dur = TextView(this@ProfileActivity).apply {
            textSize = 11f
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            setShadowLayer(4f, 0f, 1f, Color.BLACK)
            setPadding(px(7), px(6), px(7), 0)
        }
        init {
            background = rounded(cCard, 10f)
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(v: View, o: Outline) { o.setRoundRect(0, 0, v.width, v.height, 10 * dp) }
            }
            clipToOutline = true
            addView(img, LayoutParams(-1, -1))
            // soft dark band at the bottom so the numbers can be read on any picture
            addView(View(this@ProfileActivity).apply {
                background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(0x00000000, 0xAA000000.toInt()))
            }, LayoutParams(-1, px(44), Gravity.BOTTOM))
            addView(views, LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.START))
            addView(dur, LayoutParams(-2, -2, Gravity.TOP or Gravity.END))
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        profileUrl = intent.getStringExtra("url").orEmpty()
        handle = intent.getStringExtra("handle").orEmpty().ifEmpty { YtDlp.tiktokHandle(profileUrl) }
        if (profileUrl.isEmpty() && handle.isNotEmpty()) profileUrl = "https://www.tiktok.com/@$handle"
        if (profileUrl.isEmpty()) { finish(); return }
        val name = intent.getStringExtra("name").orEmpty().ifEmpty { if (handle.isNotEmpty()) "@$handle" else "Profile" }

        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = false
            isAppearanceLightNavigationBars = false
        }

        val sw = resources.displayMetrics.widthPixels
        val gap = px(6)
        val side = px(10)
        cellW = (sw - side * 2 - gap * 2) / 3
        cellH = (cellW * 1.5f).toInt()

        // ---- header: back, round avatar with the first letter, name, @handle
        val back = ImageView(this).apply {
            setImageResource(R.drawable.ic_back)
            setColorFilter(Color.parseColor("#EDF1EA"))
            contentDescription = "Back"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(Color.parseColor("#29372F"), 10f)
            setOnClickListener { finish() }
        }
        val avatar = TextView(this).apply {
            text = (name.trimStart('@').firstOrNull() ?: 'T').uppercaseChar().toString()
            textSize = 20f
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(0xFF3D8062.toInt(), 0xFF1F5A44.toInt())).apply { shape = GradientDrawable.OVAL }
        }
        val titles = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(TextView(this@ProfileActivity).apply {
                text = name
                textSize = 17f
                setTextColor(Color.WHITE)
                setTypeface(typeface, Typeface.BOLD)
                maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
            })
            addView(TextView(this@ProfileActivity).apply {
                text = if (handle.isNotEmpty()) "@$handle  \u2022  TikTok" else "TikTok"
                textSize = 12.5f
                setTextColor(cSub)
                maxLines = 1
            })
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(8), px(14), px(8))
            addView(back, LinearLayout.LayoutParams(px(40), px(40)).apply { rightMargin = px(12) })
            addView(avatar, LinearLayout.LayoutParams(px(46), px(46)).apply { rightMargin = px(12) })
            addView(titles, LinearLayout.LayoutParams(0, -2, 1f))
        }
        val label = TextView(this).apply {
            text = "VIDEOS  \u2022  tap one to download it"
            textSize = 12f
            letterSpacing = 0.1f
            setTextColor(cSub)
            setPadding(px(16), px(8), px(16), px(8))
        }

        // ---- grid
        adapter = Adapter()
        grid = GridView(this).apply {
            numColumns = 3
            horizontalSpacing = gap
            verticalSpacing = gap
            stretchMode = GridView.NO_STRETCH
            columnWidth = cellW
            setPadding(side, 0, side, px(8))
            clipToPadding = false
            isVerticalScrollBarEnabled = false
            selector = android.graphics.drawable.ColorDrawable(Color.TRANSPARENT)
            overScrollMode = View.OVER_SCROLL_NEVER
            this.adapter = this@ProfileActivity.adapter
            setOnItemClickListener { _, _, pos, _ ->
                val e = entries.getOrNull(pos) ?: return@setOnItemClickListener
                openVideo(e)
            }
            setOnScrollListener(object : AbsListView.OnScrollListener {
                override fun onScrollStateChanged(v: AbsListView?, s: Int) {}
                override fun onScroll(v: AbsListView?, first: Int, visible: Int, total: Int) {
                    if (total > 0 && first + visible >= total - 6) loadPage()
                }
            })
        }
        footer = TextView(this).apply {
            textSize = 13f
            setTextColor(cSub)
            gravity = Gravity.CENTER
            setPadding(0, px(8), 0, px(10))
            visibility = View.GONE
        }

        // ---- message (first load failed / no videos)
        msgText = TextView(this).apply {
            textSize = 14.5f
            setTextColor(Color.parseColor("#C9D3CA"))
            gravity = Gravity.CENTER
            setLineSpacing(0f, 1.15f)
        }
        fun pill(t: String, fill: Int, run: () -> Unit) = TextView(this).apply {
            text = t
            textSize = 14.5f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            background = rounded(fill, 14f)
            setOnClickListener { run() }
        }
        msgBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(px(28), px(40), px(28), px(20))
            visibility = View.GONE
            addView(msgText, LinearLayout.LayoutParams(-1, -2))
            addView(pill("Try again", cAccent) { retry() }, LinearLayout.LayoutParams(-1, px(46)).apply { topMargin = px(22) })
            addView(pill("Open profile in the browser", cCard) {
                try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(profileUrl))) } catch (e: Exception) { }
            }, LinearLayout.LayoutParams(-1, px(46)).apply { topMargin = px(10) })
        }

        val body = FrameLayout(this).apply {
            addView(grid, FrameLayout.LayoutParams(-1, -1))
            addView(msgBox, FrameLayout.LayoutParams(-1, -2, Gravity.TOP))
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(header, LinearLayout.LayoutParams(-1, -2))
            addView(label, LinearLayout.LayoutParams(-1, -2))
            addView(body, LinearLayout.LayoutParams(-1, 0, 1f))
            addView(footer, LinearLayout.LayoutParams(-1, -2))
        }
        setContentView(root)

        // the grey placeholders breathe while the first page is loading
        pulse = ValueAnimator.ofFloat(0.45f, 1f).apply {
            duration = 750
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
            addUpdateListener {
                pulseAlpha = it.animatedValue as Float
                for (i in 0 until grid.childCount) {
                    val c = grid.getChildAt(i) as? Cell ?: continue
                    c.alpha = if (c.placeholder) pulseAlpha else 1f
                }
            }
            start()
        }
        loadPage()
    }

    override fun onDestroy() {
        super.onDestroy()
        pulse?.cancel()
        pool.shutdownNow()
    }

    // ------------------------------------------------------------------ data

    private fun retry() {
        failed = false
        more = true
        msgBox.visibility = View.GONE
        loadPage()
    }

    private fun loadPage() {
        if (loading || !more || failed) return
        loading = true
        val first = entries.isEmpty()
        footer.text = if (first) "" else "Loading more..."
        footer.visibility = if (first) View.GONE else View.VISIBLE
        adapter.notifyDataSetChanged()
        val from = entries.size + 1
        thread {
            var got: List<YtDlp.Entry>? = null
            var err = ""
            try {
                got = YtDlp.profile(applicationContext, profileUrl, handle, from, from + pageSize - 1)
            } catch (e: Throwable) {
                err = YtDlp.lastError.ifEmpty { e.message ?: "" }
            }
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                loading = false
                footer.visibility = View.GONE
                val list = got
                if (list == null) {
                    if (entries.isEmpty()) showError(err) else { more = false }
                } else {
                    var added = 0
                    for (e in list) if (seen.add(e.id)) { entries.add(e); added++ }
                    if (list.size < pageSize || added == 0) more = false
                    if (entries.isEmpty()) showError("") 
                }
                adapter.notifyDataSetChanged()
            }
        }
    }

    private fun showError(why: String) {
        failed = true
        val w = why.lowercase()
        msgText.text = when {
            w.contains("login") || w.contains("cookies") || w.contains("private") ->
                "TikTok does not show this profile without a login.\n\nOpen any TikTok link in the app browser, log in there one time, then try again."
            why.isEmpty() -> "No videos were found on this profile.\n\nIt may be private or empty."
            else -> "Could not load the videos of this profile.\n\nTikTok may be blocking the list for a moment. Try again in a minute."
        }
        msgBox.visibility = View.VISIBLE
        adapter.notifyDataSetChanged()
    }

    /** Hands the video's link to the Paste screen (it shows the preview and the quality list, then Download). */
    private fun openVideo(e: YtDlp.Entry) {
        val i = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, e.url)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        startActivity(i)
        finish()
    }

    // ------------------------------------------------------------------ thumbnails

    private fun bitmapFrom(url: String): Bitmap? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        c.setRequestProperty("Referer", "https://www.tiktok.com/")
        val bytes = c.inputStream.use { it.readBytes() }
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
        var s = 1
        while (o.outWidth / (s * 2) >= cellW * 2 && o.outHeight / (s * 2) >= cellH * 2) s *= 2
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = s })
    } catch (e: Exception) { null }

    /** TikTok's own small "oEmbed" answer holds the cover picture of one video. */
    private fun coverFor(e: YtDlp.Entry): String {
        if (e.thumb.isNotBlank()) return e.thumb
        oembed[e.id]?.let { return it }
        val t = try {
            val c = URL("https://www.tiktok.com/oembed?url=" + Uri.encode(e.url)).openConnection() as HttpURLConnection
            c.connectTimeout = 8_000
            c.readTimeout = 8_000
            c.setRequestProperty("User-Agent", YouTube.UA)
            JSONObject(c.inputStream.bufferedReader().use { it.readText() }).optString("thumbnail_url")
        } catch (x: Exception) { "" }
        if (t.isNotEmpty()) oembed[e.id] = t
        return t
    }

    private fun loadThumb(e: YtDlp.Entry, cell: Cell) {
        cache.get(e.id)?.let { cell.img.setImageBitmap(it); cell.img.alpha = 1f; return }
        cell.img.setImageDrawable(null)
        try {
            pool.execute {
                val u = coverFor(e)
                val b = if (u.isNotEmpty()) bitmapFrom(u) else null
                if (b != null) cache.put(e.id, b)
                runOnUiThread {
                    if (b != null && cell.key == e.id) {
                        cell.img.setImageBitmap(b)
                        cell.img.alpha = 0f
                        cell.img.animate().alpha(1f).setDuration(180).start()
                    }
                }
            }
        } catch (x: Exception) { }
    }

    private fun fmtViews(n: Long): String = when {
        n >= 1_000_000_000L -> String.format(java.util.Locale.US, "%.1fB", n / 1e9)
        n >= 1_000_000L -> String.format(java.util.Locale.US, "%.1fM", n / 1e6)
        n >= 1_000L -> String.format(java.util.Locale.US, "%.1fK", n / 1e3)
        else -> n.toString()
    }

    private fun fmtDur(s: Double): String {
        val t = s.toInt()
        return if (t >= 3600) String.format(java.util.Locale.US, "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
        else String.format(java.util.Locale.US, "%d:%02d", t / 60, t % 60)
    }

    // ------------------------------------------------------------------ grid adapter

    private inner class Adapter : BaseAdapter() {
        // twelve pulsing tiles while the first page loads
        override fun getCount() = if (entries.isEmpty() && loading) 12 else entries.size
        override fun getItem(p: Int): Any = p
        override fun getItemId(p: Int): Long = p.toLong()
        override fun getView(p: Int, old: View?, parent: ViewGroup?): View {
            val cell = (old as? Cell) ?: Cell().apply { layoutParams = AbsListView.LayoutParams(cellW, cellH) }
            val e = entries.getOrNull(p)
            if (e == null) {
                cell.placeholder = true
                cell.key = ""
                cell.img.setImageDrawable(null)
                cell.views.text = ""
                cell.dur.text = ""
                cell.alpha = pulseAlpha
            } else {
                cell.placeholder = false
                cell.alpha = 1f
                cell.key = e.id
                cell.views.text = if (e.views >= 0) "\u25B6 " + fmtViews(e.views) else ""
                cell.dur.text = if (e.duration > 0) fmtDur(e.duration) else ""
                loadThumb(e, cell)
            }
            return cell
        }
    }
}
