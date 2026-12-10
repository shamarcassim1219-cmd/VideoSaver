package com.shamar.videosaver

import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.TextUtils
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.concurrent.thread

/**
 * Music search in a Spotify-like look. Songs come from YouTube: nothing to sign up for, no key to paste.
 * Home = recently played + colourful genre cards. Type to get search hints, search to get a "top result" card
 * and song cards. Tap a song and it plays; when it ends the next one plays, and when the list is over
 * "more like this" songs keep coming (see MusicService). A mini player sits at the bottom.
 */
class MusicOnlineActivity : AppCompatActivity() {
    private val h = Handler(Looper.getMainLooper())
    private val cBg = Color.parseColor("#121212")
    private val cCard = Color.parseColor("#1E1E1E")
    private val cSub = Color.parseColor("#B3B3B3")
    private val cGreen = Color.parseColor("#1ED760")

    private lateinit var search: EditText
    private lateinit var clear: TextView
    private lateinit var body: LinearLayout
    private lateinit var scroll: ScrollView
    private lateinit var sugBox: LinearLayout
    private lateinit var sugScroll: ScrollView
    private lateinit var miniBar: LinearLayout
    private lateinit var miniArt: ImageView
    private lateinit var miniTitle: TextView
    private lateinit var miniSub: TextView
    private lateinit var miniPlay: ImageView
    private lateinit var miniProgress: ProgressBar

    private var songs: List<YtMusic.Song> = emptyList()
    private var gen = 0
    private var inResults = false
    private var miniKey = ""
    private val titleViews = HashMap<String, TextView>()
    private var litKey = ""

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun rounded(c: Int, r: Int) = GradientDrawable().apply { setColor(c); cornerRadius = px(r).toFloat() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (MusicGate.block(this)) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg

        val top = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(8), px(16), px(2))
            addView(TextView(this@MusicOnlineActivity).apply {
                text = "‹"; textSize = 32f; setTextColor(Color.WHITE); setPadding(px(8), 0, px(12), px(4)); setOnClickListener { finish() }
            })
            addView(TextView(this@MusicOnlineActivity).apply {
                text = greeting(); textSize = 24f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }

        // the white search pill: magnifier on the left, a cross on the right once something is typed
        search = EditText(this).apply {
            hint = "What do you want to listen to?"
            setHintTextColor(Color.parseColor("#6B6B6B")); setTextColor(Color.BLACK); textSize = 15f; setSingleLine(true)
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            background = rounded(Color.WHITE, 26)
            setPadding(px(48), px(13), px(44), px(13))
            setOnEditorActionListener { _, a, _ ->
                if (a == EditorInfo.IME_ACTION_SEARCH) { startSearch(text.toString().trim()); true } else false
            }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) { typed() }
            })
        }
        clear = TextView(this).apply {
            text = "✕"; textSize = 16f; setTextColor(Color.parseColor("#444444")); gravity = Gravity.CENTER
            setPadding(px(12), px(8), px(16), px(8)); visibility = View.GONE
            setOnClickListener { search.setText(""); showHome() }
        }
        val searchRow = FrameLayout(this).apply {
            addView(search, FrameLayout.LayoutParams(-1, -2))
            addView(ImageView(this@MusicOnlineActivity).apply {
                setImageResource(R.drawable.ic_search); setColorFilter(Color.parseColor("#333333")); alpha = 0.9f
            }, FrameLayout.LayoutParams(px(22), px(22), Gravity.CENTER_VERTICAL or Gravity.START).apply { leftMargin = px(16) })
            addView(clear, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_VERTICAL or Gravity.END))
        }

        body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(16), px(6), px(16), px(24)) }
        scroll = ScrollView(this).apply { isVerticalScrollBarEnabled = false; addView(body) }
        sugBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(16), px(4), px(16), px(24)) }
        sugScroll = ScrollView(this).apply { isVerticalScrollBarEnabled = false; visibility = View.GONE; addView(sugBox); setBackgroundColor(cBg) }
        val content = FrameLayout(this).apply {
            addView(scroll, FrameLayout.LayoutParams(-1, -1))
            addView(sugScroll, FrameLayout.LayoutParams(-1, -1))
        }

        miniArt = ImageView(this).apply { scaleType = ImageView.ScaleType.CENTER_CROP; background = rounded(Color.parseColor("#333333"), 6); clipToOutline = true }
        miniTitle = TextView(this).apply {
            textSize = 14f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
        }
        miniSub = TextView(this).apply { textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = TextUtils.TruncateAt.END }
        miniPlay = ImageView(this).apply {
            setImageResource(R.drawable.ic_pause); setColorFilter(Color.WHITE)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(px(8), px(8), px(8), px(8))
            setOnClickListener { MusicService.send(this@MusicOnlineActivity, "toggle") }
        }
        miniProgress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 1000
            progressTintList = ColorStateList.valueOf(Color.WHITE)
            progressBackgroundTintList = ColorStateList.valueOf(Color.parseColor("#55FFFFFF"))
        }
        miniBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(Color.parseColor("#2A2A2A"), 10)
            visibility = View.GONE
            addView(LinearLayout(this@MusicOnlineActivity).apply {
                gravity = Gravity.CENTER_VERTICAL
                setPadding(px(8), px(8), px(8), px(6))
                addView(miniArt, LinearLayout.LayoutParams(px(44), px(44)).apply { rightMargin = px(10) })
                addView(LinearLayout(this@MusicOnlineActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(miniTitle); addView(miniSub)
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(miniPlay, LinearLayout.LayoutParams(px(44), px(44)))
            })
            addView(miniProgress, LinearLayout.LayoutParams(-1, px(2)).apply { setMargins(px(10), 0, px(10), px(4)) })
            setOnClickListener { startActivity(Intent(this@MusicOnlineActivity, MusicActivity::class.java)) }
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(top, LinearLayout.LayoutParams(-1, -2))
            addView(searchRow, LinearLayout.LayoutParams(-1, -2).apply { setMargins(px(16), px(8), px(16), px(8)) })
            addView(content, LinearLayout.LayoutParams(-1, 0, 1f))
            addView(miniBar, LinearLayout.LayoutParams(-1, -2).apply { setMargins(px(8), px(4), px(8), px(8)) })
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            v.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }
        setContentView(root)

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                when {
                    sugScroll.visibility == View.VISIBLE -> { hideSuggestions(); hideKeyboard() }
                    inResults -> { search.setText(""); showHome() }
                    else -> { isEnabled = false; onBackPressedDispatcher.onBackPressed() }
                }
            }
        })
        showHome()
    }

    private fun greeting(): String {
        val hr = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
        return when { hr < 5 -> "Late night vibes"; hr < 12 -> "Good morning"; hr < 18 -> "Good afternoon"; else -> "Good evening" }
    }

    private fun hideKeyboard() {
        try { (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(search.windowToken, 0) } catch (e: Exception) { }
    }

    // ------------------------------------------------------------------ small building blocks
    private fun label(t: String) = TextView(this).apply {
        text = t; textSize = 20f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); setPadding(px(2), px(18), 0, px(10))
    }

    private fun artView(size: Int, radius: Int) = ImageView(this).apply {
        scaleType = ImageView.ScaleType.CENTER_CROP
        background = rounded(Color.parseColor("#2C2C2E"), radius)
        clipToOutline = true
        layoutParams = LinearLayout.LayoutParams(px(size), px(size))
    }

    // ------------------------------------------------------------------ home
    private fun showHome() {
        inResults = false
        gen++
        hideSuggestions()
        titleViews.clear(); litKey = ""
        body.removeAllViews()

        val rec = YtMusic.recents(this)
        if (rec.isNotEmpty()) {
            body.addView(label("Recently played"))
            val shelf = LinearLayout(this)
            for ((i, s) in rec.withIndex()) {
                shelf.addView(LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(artView(128, 10).also { YtMusic.Art.into(it, s.thumb) })
                    addView(TextView(this@MusicOnlineActivity).apply {
                        text = s.title; textSize = 13f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
                        maxLines = 2; ellipsize = TextUtils.TruncateAt.END; setPadding(0, px(8), 0, 0)
                    }, LinearLayout.LayoutParams(px(128), -2))
                    addView(TextView(this@MusicOnlineActivity).apply {
                        text = s.artist; textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                    }, LinearLayout.LayoutParams(px(128), -2))
                    setOnClickListener { play(rec, i) }
                }, LinearLayout.LayoutParams(-2, -2).apply { rightMargin = px(14) })
            }
            body.addView(HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; addView(shelf) })
        }

        body.addView(label("Browse all"))
        val g = YtMusic.genres
        var i = 0
        while (i < g.size) {
            val row = LinearLayout(this)
            row.addView(genreCard(g[i]), LinearLayout.LayoutParams(0, px(92), 1f))
            if (i + 1 < g.size) row.addView(genreCard(g[i + 1]), LinearLayout.LayoutParams(0, px(92), 1f).apply { leftMargin = px(12) })
            else row.addView(View(this), LinearLayout.LayoutParams(0, px(92), 1f).apply { leftMargin = px(12) })
            body.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(12) })
            i += 2
        }
        scroll.scrollTo(0, 0)
    }

    private fun genreCard(gn: YtMusic.Genre): View = FrameLayout(this).apply {
        background = rounded(gn.color, 10)
        clipChildren = true
        addView(TextView(this@MusicOnlineActivity).apply {
            text = gn.name; textSize = 16f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
        }, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.START).apply { setMargins(px(14), px(12), px(14), 0) })
        addView(TextView(this@MusicOnlineActivity).apply {
            text = gn.emoji; textSize = 40f; rotation = 24f
        }, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.END).apply { setMargins(0, 0, px(8), px(2)) })
        setOnClickListener { search.setText(gn.name); search.setSelection(search.text.length); hideSuggestions(); startSearch(gn.query) }
    }

    // ------------------------------------------------------------------ typing hints
    private val hintRun = Runnable {
        val q = search.text.toString().trim()
        if (q.length < 2) return@Runnable
        thread {
            val l = YtMusic.suggest(q)
            runOnUiThread { if (search.text.toString().trim() == q) showSuggestions(q, l) }
        }
    }

    private fun typed() {
        val q = search.text.toString().trim()
        clear.visibility = if (search.text.isNotEmpty()) View.VISIBLE else View.GONE
        h.removeCallbacks(hintRun)
        if (q.length >= 2) h.postDelayed(hintRun, 250) else hideSuggestions()
    }

    private fun showSuggestions(q: String, l: List<String>) {
        if (l.isEmpty() || !search.hasFocus()) { hideSuggestions(); return }
        sugBox.removeAllViews()
        for (s in l) {
            sugBox.addView(LinearLayout(this).apply {
                gravity = Gravity.CENTER_VERTICAL
                setPadding(px(2), px(13), px(2), px(13))
                addView(ImageView(this@MusicOnlineActivity).apply { setImageResource(R.drawable.ic_search); setColorFilter(cSub) },
                    LinearLayout.LayoutParams(px(20), px(20)).apply { rightMargin = px(16) })
                addView(TextView(this@MusicOnlineActivity).apply {
                    text = s; textSize = 16f; setTextColor(Color.WHITE); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                }, LinearLayout.LayoutParams(0, -2, 1f))
                setOnClickListener { search.setText(s); search.setSelection(s.length); startSearch(s) }
            })
        }
        sugScroll.visibility = View.VISIBLE
    }

    private fun hideSuggestions() {
        h.removeCallbacks(hintRun)
        sugScroll.visibility = View.GONE
    }

    // ------------------------------------------------------------------ search + results
    private fun startSearch(q: String) {
        if (q.isEmpty()) return
        hideSuggestions(); hideKeyboard(); search.clearFocus()
        inResults = true
        val my = ++gen
        body.removeAllViews()
        titleViews.clear(); litKey = ""
        body.addView(LinearLayout(this).apply {
            gravity = Gravity.CENTER; orientation = LinearLayout.VERTICAL; setPadding(0, px(60), 0, 0)
            addView(ProgressBar(this@MusicOnlineActivity).apply { indeterminateTintList = ColorStateList.valueOf(cGreen) }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(TextView(this@MusicOnlineActivity).apply { text = "Finding songs…"; textSize = 14f; setTextColor(cSub); setPadding(0, px(12), 0, 0) })
        })
        thread {
            var out: List<YtMusic.Song> = emptyList()
            var err = ""
            try { out = YtMusic.search(q) } catch (e: Exception) { err = "Could not reach YouTube. Check the internet and try again." }
            runOnUiThread {
                if (my != gen) return@runOnUiThread
                songs = out
                showResults(q, err)
            }
        }
    }

    private fun showResults(q: String, err: String) {
        body.removeAllViews()
        titleViews.clear(); litKey = ""
        if (songs.isEmpty()) {
            body.addView(TextView(this).apply {
                text = err.ifEmpty { "No songs found for \"$q\"" }
                textSize = 15f; setTextColor(cSub); gravity = Gravity.CENTER; setPadding(px(20), px(60), px(20), 0)
            }, LinearLayout.LayoutParams(-1, -2))
            return
        }
        body.addView(label("Top result"))
        body.addView(topCard(songs[0]), LinearLayout.LayoutParams(-1, -2))
        if (songs.size > 1) {
            body.addView(label("Songs"))
            for (i in 1 until songs.size) {
                body.addView(songRow(songs[i], i), LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            }
        }
        scroll.scrollTo(0, 0)
    }

    /** The big first card: cover, name, singer and a round green play button. */
    private fun topCard(s: YtMusic.Song): View {
        val art = artView(104, 10).also { YtMusic.Art.into(it, s.thumb) }
        val title = TextView(this).apply {
            text = s.title; textSize = 19f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
            maxLines = 2; ellipsize = TextUtils.TruncateAt.END
        }
        titleViews[s.url] = title
        val playBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_play); setColorFilter(Color.BLACK)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(px(12), px(12), px(12), px(12))
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cGreen) }
            setOnClickListener { play(songs, 0) }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(cCard, 12)
            setPadding(px(16), px(16), px(16), px(16))
            addView(art)
            addView(title, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(14) })
            addView(LinearLayout(this@MusicOnlineActivity).apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(LinearLayout(this@MusicOnlineActivity).apply {
                    gravity = Gravity.CENTER_VERTICAL
                    addView(TextView(this@MusicOnlineActivity).apply {
                        text = "Song"; textSize = 11f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
                        background = rounded(Color.parseColor("#33FFFFFF"), 12); setPadding(px(10), px(3), px(10), px(3))
                    })
                    addView(TextView(this@MusicOnlineActivity).apply {
                        text = "  " + s.artist + if (s.secs > 0) "  •  " + YtMusic.time(s.secs) else ""
                        textSize = 13f; setTextColor(cSub); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                    })
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(playBtn, LinearLayout.LayoutParams(px(52), px(52)))
            }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })
            setOnClickListener { play(songs, 0) }
        }
    }

    /** A small song card: cover, name, singer + length, and a + that adds it to the play queue. */
    private fun songRow(s: YtMusic.Song, i: Int): View {
        val title = TextView(this).apply {
            text = s.title; textSize = 15f; setTextColor(Color.WHITE); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
        }
        titleViews[s.url] = title
        val sub = TextView(this).apply {
            text = s.artist + if (s.secs > 0) "  •  " + YtMusic.time(s.secs) else ""
            textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = TextUtils.TruncateAt.END
        }
        val add = ImageView(this).apply {
            setImageResource(R.drawable.ic_add); setColorFilter(cSub)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(px(10), px(10), px(10), px(10))
            setOnClickListener {
                MusicService.addToQueue(this@MusicOnlineActivity, listOf(YtMusic.toTrack(s)))
                YtMusic.pushRecent(this@MusicOnlineActivity, s)
                Toast.makeText(this@MusicOnlineActivity, "Added to queue", Toast.LENGTH_SHORT).show()
            }
        }
        return LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(cCard, 12)
            setPadding(px(10), px(10), px(4), px(10))
            addView(artView(54, 8).also { YtMusic.Art.into(it, s.thumb) }, LinearLayout.LayoutParams(px(54), px(54)).apply { rightMargin = px(12) })
            addView(LinearLayout(this@MusicOnlineActivity).apply { orientation = LinearLayout.VERTICAL; addView(title); addView(sub) }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(add, LinearLayout.LayoutParams(px(44), px(44)))
            setOnClickListener { play(songs, i) }
        }
    }

    private fun play(list: List<YtMusic.Song>, i: Int) {
        if (list.isEmpty()) return
        val at = i.coerceIn(0, list.size - 1)
        YtMusic.pushRecent(this, list[at])
        MusicService.start(this, list.map { YtMusic.toTrack(it) }, at)
        startActivity(Intent(this, MusicActivity::class.java))
    }

    // ------------------------------------------------------------------ mini player + highlighted song
    private val tick = object : Runnable {
        override fun run() {
            val s = MusicService.inst
            val t = s?.current
            if (s == null || t == null) {
                miniBar.visibility = View.GONE
            } else {
                miniBar.visibility = View.VISIBLE
                miniTitle.text = t.title
                miniSub.text = if (s.loading) "Loading…" else t.artist.ifEmpty { if (s.playing) "Playing" else "Paused" }
                miniPlay.setImageResource(if (s.playing) R.drawable.ic_pause else R.drawable.ic_play)
                val d = s.duration
                miniProgress.progress = if (d > 0) (s.position.toLong() * 1000 / d).toInt() else 0
                val key = if (t.isYt) t.ytUrl else t.uri
                if (key != miniKey) {
                    miniKey = key
                    if (t.thumb.isNotEmpty()) YtMusic.Art.into(miniArt, t.thumb) { b -> miniBar.background = rounded(YtMusic.tone(b), 10) }
                    else { miniArt.setImageDrawable(null); miniBar.background = rounded(Color.parseColor("#2A2A2A"), 10) }
                }
            }
            // the song that plays now shows green in the list
            val now = if (t != null && t.isYt) t.ytUrl else ""
            if (now != litKey) {
                titleViews[litKey]?.setTextColor(Color.WHITE)
                titleViews[now]?.setTextColor(cGreen)
                litKey = now
            }
            h.postDelayed(this, 500)
        }
    }

    override fun onResume() { super.onResume(); AppUpdater.check(this); miniKey = ""; litKey = ""; h.post(tick) }
    override fun onPause() { h.removeCallbacks(tick); super.onPause() }
}
