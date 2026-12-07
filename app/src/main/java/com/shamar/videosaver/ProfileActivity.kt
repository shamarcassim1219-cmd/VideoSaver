package com.shamar.videosaver

import android.content.Intent
import android.content.res.ColorStateList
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
import android.widget.ProgressBar
import android.widget.Toast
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
    private val cBg = Color.parseColor("#000000")
    private val cCard = Color.parseColor("#1C1C1E")
    private val cAccent = Color.parseColor("#34C759")
    private val cSub = Color.parseColor("#8E8E93")

    private val dp by lazy { resources.displayMetrics.density }
    private fun px(v: Int) = (v * dp).toInt()
    private fun rounded(fill: Int, r: Float) = GradientDrawable().apply { setColor(fill); cornerRadius = r * dp }

    private val entries = ArrayList<YtDlp.Entry>()
    private val seen = HashSet<String>()
    private val pageSize = 24
    private var loading = false
    private var more = true
    private var cursor = "0"
    private var viaTikwm = true
    private var failed = false

    private lateinit var frame: FrameLayout
    private lateinit var grid: GridView
    private lateinit var adapter: Adapter
    private lateinit var msgBox: LinearLayout
    private lateinit var msgText: TextView
    private lateinit var footer: TextView
    private lateinit var profileUrl: String
    private lateinit var handle: String
    private var isIg = false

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
        val caption = TextView(this@ProfileActivity).apply {
            textSize = 11f
            setTextColor(Color.parseColor("#E5E5EA"))
            gravity = Gravity.CENTER
            maxLines = 5
            ellipsize = android.text.TextUtils.TruncateAt.END
            setPadding(px(8), px(8), px(8), px(8))
        }
        val check = TextView(this@ProfileActivity).apply {
            text = "\u2713"; textSize = 14f; gravity = Gravity.CENTER; setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#34C759")); setStroke(px(2), Color.WHITE) }
            visibility = View.GONE
        }
        init {
            background = rounded(cCard, 14f)
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(v: View, o: Outline) { o.setRoundRect(0, 0, v.width, v.height, 10 * dp) }
            }
            clipToOutline = true
            addView(img, LayoutParams(-1, -1))
            addView(caption, LayoutParams(-1, -1))
            // soft dark band at the bottom so the numbers can be read on any picture
            addView(View(this@ProfileActivity).apply {
                background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(0x00000000, 0xAA000000.toInt()))
            }, LayoutParams(-1, px(44), Gravity.BOTTOM))
            addView(views, LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.START))
            addView(dur, LayoutParams(-2, -2, Gravity.TOP or Gravity.END))
            addView(check, LayoutParams(px(26), px(26), Gravity.TOP or Gravity.START).apply { setMargins(px(6), px(6), 0, 0) })
        }
    }

    // ---- select several videos and download them together
    private var selecting = false
    private val picked = LinkedHashSet<String>()
    private lateinit var selPill: TextView
    private lateinit var dlBar: TextView

    private fun setSelecting(on: Boolean) {
        selecting = on
        if (!on) picked.clear()
        selPill.text = if (on) "Cancel" else "Select"
        updateSel()
        this@ProfileActivity.adapter.notifyDataSetChanged()
    }

    private fun updateSel() {
        dlBar.visibility = if (selecting) View.VISIBLE else View.GONE
        dlBar.text = if (picked.isEmpty()) "Tap videos to select" else "Download ${picked.size} video" + (if (picked.size > 1) "s" else "")
        dlBar.alpha = if (picked.isEmpty()) 0.6f else 1f
    }

    private fun downloadPicked() {
        val urls = ArrayList(entries.filter { picked.contains(it.id) && !it.photo }.map { it.url })
        if (urls.isEmpty()) return
        startActivity(Intent(this, MainActivity::class.java).putStringArrayListExtra("batch_urls", urls)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP))
        finish()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        profileUrl = intent.getStringExtra("url").orEmpty()
        handle = intent.getStringExtra("handle").orEmpty().ifEmpty { YtDlp.tiktokHandle(profileUrl) }
        if (profileUrl.isEmpty() && handle.isNotEmpty()) profileUrl = "https://www.tiktok.com/@$handle"
        if (profileUrl.isEmpty()) { finish(); return }
        isIg = profileUrl.contains("instagram.com")
        viaTikwm = !isIg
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
            setColorFilter(Color.parseColor("#FFFFFF"))
            contentDescription = "Back"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(Color.parseColor("#2C2C2E"), 14f)
            setOnClickListener { finish() }
        }
        val avatar = TikTokAvatar.view(this, name, if (isIg) "ig:$handle" else handle, px(46), 20f)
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
                text = (if (handle.isNotEmpty()) "@$handle  \u2022  " else "") + (if (isIg) "Instagram" else "TikTok")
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
            if (!isIg && handle.isNotEmpty()) {
                val f = TextView(this@ProfileActivity).apply {
                    textSize = 12.5f; gravity = Gravity.CENTER; setTypeface(typeface, Typeface.BOLD)
                    setPadding(px(12), px(7), px(12), px(7))
                }
                fun paint() {
                    val on = Follow.isFollowing(this@ProfileActivity, handle)
                    f.text = if (on) "Following" else "Follow"
                    f.setTextColor(if (on) Color.WHITE else Color.BLACK)
                    f.background = rounded(if (on) Color.parseColor("#2C2C2E") else Color.WHITE, 16f)
                }
                paint()
                f.setOnClickListener {
                    val on = Follow.toggle(this@ProfileActivity, handle, entries.firstOrNull()?.id ?: "")
                    paint()
                    android.widget.Toast.makeText(this@ProfileActivity,
                        if (on) "You will get a notification when @$handle posts" else "Unfollowed", android.widget.Toast.LENGTH_SHORT).show()
                }
                addView(f, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = px(6) })
            }
            if (isIg && handle.isNotEmpty()) addView(TextView(this@ProfileActivity).apply {
                text = "Stories"; textSize = 12.5f; gravity = Gravity.CENTER; setTypeface(typeface, Typeface.BOLD)
                setTextColor(Color.BLACK); background = rounded(Color.WHITE, 16f)
                setPadding(px(12), px(7), px(12), px(7))
                setOnClickListener {
                    // stories need an Instagram login: the app browser keeps it, and the video finder picks up each story
                    android.widget.Toast.makeText(this@ProfileActivity, "Log in to Instagram if asked, then play a story and tap Found", android.widget.Toast.LENGTH_LONG).show()
                    startActivity(Intent(this@ProfileActivity, MainActivity::class.java).putExtra("browse_url", "https://www.instagram.com/stories/$handle/")
                        .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP))
                    finish()
                }
            }, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = px(6) })
            selPill = TextView(this@ProfileActivity).apply {
                text = "Select"; textSize = 12.5f; gravity = Gravity.CENTER; setTypeface(typeface, Typeface.BOLD)
                setTextColor(Color.parseColor("#34C759"))
                setPadding(px(10), px(7), px(4), px(7))
                setOnClickListener { setSelecting(!selecting) }
            }
            addView(selPill, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = px(4) })
        }
        val label = TextView(this).apply {
            text = "VIDEOS  \u2022  tap one to play it"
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
                if (selecting) {
                    if (e.photo) { android.widget.Toast.makeText(this@ProfileActivity, "Photo posts are not added", android.widget.Toast.LENGTH_SHORT).show(); return@setOnItemClickListener }
                    if (!picked.remove(e.id)) picked.add(e.id)
                    updateSel()
                    this@ProfileActivity.adapter.notifyDataSetChanged()
                    return@setOnItemClickListener
                }
                openPlayer(pos)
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
            setTextColor(Color.parseColor("#E5E5EA"))
            gravity = Gravity.CENTER
            setLineSpacing(0f, 1.15f)
        }
        fun pill(t: String, fill: Int, run: () -> Unit) = TextView(this).apply {
            text = t
            textSize = 14.5f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            background = rounded(fill, 18f)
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
                // shows the page in the app browser: tap a video there and the app picks it up
                startActivity(Intent(this@ProfileActivity, MainActivity::class.java).putExtra("browse_url", profileUrl)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP))
                finish()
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
            dlBar = TextView(this@ProfileActivity).apply {
                textSize = 15f; gravity = Gravity.CENTER; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
                background = rounded(Color.parseColor("#34C759"), 16f)
                visibility = View.GONE
                setOnClickListener { downloadPicked() }
            }
            addView(dlBar, LinearLayout.LayoutParams(-1, px(50)).apply { setMargins(px(12), px(6), px(12), px(12)) })
        }
        frame = FrameLayout(this)
        frame.addView(root, FrameLayout.LayoutParams(-1, -1))
        setContentView(frame)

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
        player?.release()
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
        this@ProfileActivity.adapter.notifyDataSetChanged()
        val from = entries.size + 1
        thread {
            var got: List<YtDlp.Entry>? = null
            var hasMore: Boolean? = null
            var err = ""
            try {
                if (first) {
                    val pg = ProfileFeed.firstPage(applicationContext, profileUrl, handle)
                    got = pg.items; viaTikwm = pg.viaTikwm; cursor = pg.next; hasMore = pg.more
                } else if (viaTikwm) {
                    val pg = ProfileFeed.tikwm(handle, cursor, 20)
                    if (pg != null && pg.items.isNotEmpty()) {
                        got = pg.items; cursor = pg.next; hasMore = pg.more
                    } else {
                        viaTikwm = false   // tikwm did not answer: yt-dlp continues from here
                        got = YtDlp.profile(applicationContext, profileUrl, handle, from, from + pageSize - 1)
                    }
                } else {
                    got = YtDlp.profile(applicationContext, profileUrl, handle, from, from + pageSize - 1)
                }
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
                    val hm = hasMore
                    more = if (hm != null) hm && added > 0 else !(list.size < pageSize || added == 0)
                    if (entries.isEmpty()) showError("")
                }
                this@ProfileActivity.adapter.notifyDataSetChanged()
            }
        }
    }

    private fun showError(why: String) {
        failed = true
        val w = why.lowercase()
        msgText.text = when {
            w.contains("login") || w.contains("cookies") || w.contains("private") || w.contains("rate-limit") || w.contains("empty media") ->
                (if (isIg) "Instagram" else "TikTok") + " does not show this profile without a login.\n\nOpen any " + (if (isIg) "Instagram" else "TikTok") + " link in the app browser, log in there one time, then try again."
            why.isEmpty() -> "No videos were found on this profile.\n\nIt may be private or empty."
            else -> "Could not load the videos of this profile.\n\n" + (if (isIg) "Instagram" else "TikTok") + " may be blocking the list for a moment. Try again in a minute."
        }
        msgBox.visibility = View.VISIBLE
        this@ProfileActivity.adapter.notifyDataSetChanged()
    }

    // ------------------------------------------------------------------ player (plays the video right here)

    private var overlay: FrameLayout? = null
    private var stage: FrameLayout? = null
    private var ovTitle: TextView? = null
    private var player: PreviewPlayer? = null
    private var playIdx = -1
    private var playGen = 0
    private val streams = ConcurrentHashMap<String, TikTokStream.Stream>()

    private fun statusBarHeight(): Int {
        val id = resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (id > 0) resources.getDimensionPixelSize(id) else px(24)
    }

    private fun roundBtn(t: String, run: () -> Unit) = TextView(this).apply {
        text = t
        textSize = 17f
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        background = GradientDrawable().apply { setColor(0x99000000.toInt()); shape = GradientDrawable.OVAL }
        setOnClickListener { run() }
    }

    private fun buildOverlay(): FrameLayout {
        val ov = FrameLayout(this).apply { setBackgroundColor(Color.BLACK); isClickable = true }
        val st = FrameLayout(this)
        ov.addView(st, FrameLayout.LayoutParams(-1, -1))
        stage = st

        val close = ImageView(this).apply {
            setImageResource(R.drawable.ic_back)
            setColorFilter(Color.WHITE)
            contentDescription = "Close"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(0x99000000.toInt(), 16f)
            setOnClickListener { closePlayer() }
        }
        val title = TextView(this).apply {
            textSize = 14f
            setTextColor(Color.WHITE)
            setShadowLayer(5f, 0f, 1f, Color.BLACK)
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        ovTitle = title
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), statusBarHeight() + px(8), px(14), px(8))
            addView(close, LinearLayout.LayoutParams(px(40), px(40)).apply { rightMargin = px(10) })
            addView(title, LinearLayout.LayoutParams(0, -2, 1f))
        }
        ov.addView(top, FrameLayout.LayoutParams(-1, -2, Gravity.TOP))

        // previous / next video of this creator
        val side = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(roundBtn("\u25B2") { step(-1) }, LinearLayout.LayoutParams(px(44), px(44)))
            addView(roundBtn("\u25BC") { step(1) }, LinearLayout.LayoutParams(px(44), px(44)).apply { topMargin = px(12) })
        }
        ov.addView(side, FrameLayout.LayoutParams(-2, -2, Gravity.END or Gravity.CENTER_VERTICAL).apply { rightMargin = px(12) })

        val dl = TextView(this).apply {
            text = "Download"
            textSize = 15f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            background = rounded(cAccent, 18f)
            setOnClickListener { entries.getOrNull(playIdx)?.let { openVideo(it) } }
        }
        ov.addView(dl, FrameLayout.LayoutParams(-1, px(48), Gravity.BOTTOM).apply {
            setMargins(px(16), 0, px(16), px(26))
        })
        return ov
    }

    private fun closePlayer() {
        playGen++
        player?.release()
        player = null
        stage?.removeAllViews()
        overlay?.visibility = View.GONE
    }

    private fun step(d: Int) {
        val n = playIdx + d
        if (n < 0) return
        if (n >= entries.size) {
            Toast.makeText(this, "Loading more...", Toast.LENGTH_SHORT).show()
            loadPage()
            return
        }
        openPlayer(n)
        if (n >= entries.size - 3) loadPage()
    }

    /** Nothing played: an Instagram post may be a photo or carousel, so it opens on the download page instead. */
    private fun giveUp(e: YtDlp.Entry) {
        if (isIg) {
            Toast.makeText(this, "Opening on the download page", Toast.LENGTH_SHORT).show()
            openVideo(e)
        } else Toast.makeText(this, "Could not play this video", Toast.LENGTH_LONG).show()
    }

    /** Looks up the next video's address while this one plays, so "next" starts at once. */
    private fun prefetch(idx: Int) {
        val e = entries.getOrNull(idx) ?: return
        if (e.play.isNotEmpty() || e.photo || streams.containsKey(e.url)) return
        thread { TikTokStream.quick(e.url)?.let { streams[e.url] = it } }
    }

    /** The address to play at this try: 0 = the plain MP4 the list already gave, 1 = read from the video page, 2 = yt-dlp. */
    private fun streamFor(e: YtDlp.Entry, level: Int): TikTokStream.Stream? = when (level) {
        0 -> if (e.play.isNotEmpty()) TikTokStream.Stream(e.play, mapOf("User-Agent" to YouTube.UA)) else null
        1 -> if (isIg) null else (streams[e.url] ?: TikTokStream.quick(e.url)?.also { streams[e.url] = it })
        else -> TikTokStream.viaYtDlp(applicationContext, e.url)
    }

    /** Plays entry [idx] full screen on top of the grid. [level] = which way to get the video (see streamFor). */
    private fun openPlayer(idx: Int, level: Int = 0) {
        val e = entries.getOrNull(idx) ?: return
        if (e.photo) { openVideo(e); return }   // a photo post has no video: the download page handles it
        val ov = overlay ?: buildOverlay().also {
            overlay = it
            frame.addView(it, FrameLayout.LayoutParams(-1, -1))
        }
        ov.visibility = View.VISIBLE
        playIdx = idx
        val gen = ++playGen
        player?.release()
        player = null
        val st = stage ?: return
        st.removeAllViews()
        ovTitle?.text = e.title

        // the cover picture is shown at once, the video replaces it as soon as it is ready
        val poster = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.BLACK)
        }
        cache.get(e.id)?.let { poster.setImageBitmap(it) }
        st.addView(poster, FrameLayout.LayoutParams(-1, -1))
        val spin = ProgressBar(this).apply { indeterminateTintList = ColorStateList.valueOf(Color.WHITE) }
        st.addView(spin, FrameLayout.LayoutParams(px(44), px(44), Gravity.CENTER))

        thread {
            val s = streamFor(e, level)
            runOnUiThread {
                if (gen != playGen || isFinishing || isDestroyed) return@runOnUiThread
                if (s == null) {
                    if (level < 2) openPlayer(idx, level + 1)
                    else {
                        st.removeView(spin)
                        giveUp(e)
                    }
                    return@runOnUiThread
                }
                st.removeView(spin)
                val pp = PreviewPlayer(this, s.url, s.headers, poster) { }
                pp.hideFullscreenButton()
                pp.onFail = {
                    if (gen == playGen) {
                        if (level < 2) { if (level == 1) streams.remove(e.url); openPlayer(idx, level + 1) }
                        else giveUp(e)
                    }
                }
                player = pp
                st.addView(pp, FrameLayout.LayoutParams(-1, -1))
                prefetch(idx + 1)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (overlay?.visibility == View.VISIBLE) closePlayer() else super.onBackPressed()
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
        c.setRequestProperty("Referer", if (isIg) "https://www.instagram.com/" else "https://www.tiktok.com/")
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
        if (isIg) return ""   // Instagram has no cover look-up: the tile shows the caption instead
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
                cell.caption.text = ""
                cell.alpha = pulseAlpha
                cell.check.visibility = View.GONE
            } else {
                cell.check.visibility = if (selecting && picked.contains(e.id)) View.VISIBLE else View.GONE
                cell.placeholder = false
                cell.alpha = 1f
                cell.key = e.id
                cell.views.text = if (e.views >= 0) "\u25B6 " + fmtViews(e.views) else ""
                cell.dur.text = if (e.duration > 0) fmtDur(e.duration) else ""
                cell.caption.text = if (e.thumb.isEmpty() && isIg) e.title.ifEmpty { "Post" } else ""
                loadThumb(e, cell)
            }
            return cell
        }
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
    }
}
