package com.shamar.videosaver

import android.app.DownloadManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.BaseAdapter
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/**
 * Free music (Jamendo): search or browse by style, play (streams), and download. Every song here is published by its
 * artist under a Creative Commons licence, so it can be streamed and saved legally. Needs a free Jamendo "client id"
 * (devportal.jamendo.com), pasted once on this screen.
 */
class MusicOnlineActivity : AppCompatActivity() {
    private class T(val id: String, val title: String, val artist: String, val image: String, val stream: String, val dl: String, val dlOk: Boolean, val secs: Int)

    private val h = Handler(Looper.getMainLooper())
    private val cBg = Color.BLACK
    private val cCard = Color.parseColor("#1C1C1E")
    private val cSub = Color.parseColor("#8E8E93")
    private val cGreen = Color.parseColor("#34C759")
    private val styles = listOf("Popular", "Pop", "Rock", "Electronic", "Hip hop", "Jazz", "Classical", "Lounge", "Ambient", "Folk", "Metal")

    private var tracks: List<T> = emptyList()
    private var gen = 0
    private var style = "Popular"
    private lateinit var search: EditText
    private lateinit var list: ListView
    private lateinit var status: TextView
    private lateinit var keyBox: LinearLayout
    private lateinit var chips: LinearLayout
    private val thumbs = ConcurrentHashMap<String, Bitmap>()
    private val thumbBusy = ConcurrentHashMap.newKeySet<String>()

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun rounded(c: Int, r: Int) = GradientDrawable().apply { setColor(c); cornerRadius = px(r).toFloat() }
    private fun prefs() = getSharedPreferences("vidro", Context.MODE_PRIVATE)
    private fun key() = prefs().getString("jamendo_id", "")?.trim().orEmpty()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = cBg
        window.navigationBarColor = cBg

        val top = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(10), px(16), px(6))
            addView(TextView(this@MusicOnlineActivity).apply {
                text = "‹"; textSize = 32f; setTextColor(Color.WHITE); setPadding(px(6), 0, px(14), px(4)); setOnClickListener { finish() }
            })
            addView(TextView(this@MusicOnlineActivity).apply {
                text = "Free music"; textSize = 22f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }

        // one-time key box
        val keyInput = EditText(this).apply {
            hint = "Paste your Jamendo client id"
            setHintTextColor(Color.parseColor("#636366")); setTextColor(Color.WHITE); textSize = 14f; setSingleLine(true)
            background = rounded(cCard, 12); setPadding(px(14), px(11), px(14), px(11))
        }
        keyBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(cCard, 16)
            setPadding(px(16), px(14), px(16), px(14))
            addView(TextView(this@MusicOnlineActivity).apply {
                text = "Songs come from Jamendo: music that artists share for free (Creative Commons). Make a free account at devportal.jamendo.com, create an app, and paste its client id here once."
                textSize = 13f; setTextColor(cSub)
            })
            addView(keyInput, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
            addView(TextView(this@MusicOnlineActivity).apply {
                text = "Save"; textSize = 15f; setTextColor(Color.parseColor("#04220F")); setTypeface(typeface, Typeface.BOLD)
                gravity = Gravity.CENTER; background = rounded(cGreen, 12); setPadding(px(14), px(11), px(14), px(11))
                setOnClickListener {
                    val k = keyInput.text.toString().trim()
                    if (k.length < 4) { Toast.makeText(this@MusicOnlineActivity, "That does not look like a client id", Toast.LENGTH_SHORT).show(); return@setOnClickListener }
                    prefs().edit().putString("jamendo_id", k).apply()
                    refreshKeyBox(); run()
                }
            }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
        }

        search = EditText(this).apply {
            hint = "Search songs, singers or albums"
            setHintTextColor(Color.parseColor("#636366")); setTextColor(Color.WHITE); textSize = 15f; setSingleLine(true)
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            background = rounded(cCard, 14); setPadding(px(16), px(12), px(16), px(12))
            setOnEditorActionListener { _, a, _ -> if (a == EditorInfo.IME_ACTION_SEARCH) { run(); true } else false }
        }

        chips = LinearLayout(this).apply { setPadding(0, px(10), 0, px(4)) }
        drawChips()

        status = TextView(this).apply { textSize = 13f; setTextColor(cSub); setPadding(px(4), px(8), px(4), px(6)) }

        list = ListView(this).apply {
            divider = null; dividerHeight = 0; setBackgroundColor(cBg)
            selector = android.graphics.drawable.ColorDrawable(Color.TRANSPARENT)
            adapter = Adapter()
            setOnItemClickListener { _, _, i, _ -> play(i) }
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(top, LinearLayout.LayoutParams(-1, -2))
            addView(LinearLayout(this@MusicOnlineActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(16), 0, px(16), 0)
                addView(keyBox, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
                addView(search, LinearLayout.LayoutParams(-1, -2))
                addView(HorizontalScrollView(this@MusicOnlineActivity).apply { isHorizontalScrollBarEnabled = false; addView(chips) }, LinearLayout.LayoutParams(-1, -2))
                addView(status, LinearLayout.LayoutParams(-1, -2))
            }, LinearLayout.LayoutParams(-1, -2))
            addView(list, LinearLayout.LayoutParams(-1, 0, 1f).apply { setMargins(px(16), 0, px(16), 0) })
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            v.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }
        setContentView(root)
        refreshKeyBox()
        if (key().isNotEmpty()) run()
    }

    private fun refreshKeyBox() {
        val has = key().isNotEmpty()
        keyBox.visibility = if (has) View.GONE else View.VISIBLE
        search.visibility = if (has) View.VISIBLE else View.GONE
        chips.parent.let { (it as View).visibility = if (has) View.VISIBLE else View.GONE }
    }

    private fun drawChips() {
        chips.removeAllViews()
        for (s in styles) {
            chips.addView(TextView(this).apply {
                text = s; textSize = 14f; setTypeface(typeface, Typeface.BOLD)
                setTextColor(if (s == style) Color.parseColor("#04220F") else Color.WHITE)
                background = rounded(if (s == style) cGreen else cCard, 20)
                setPadding(px(16), px(8), px(16), px(8))
                setOnClickListener { style = s; search.setText(""); drawChips(); run() }
            }, LinearLayout.LayoutParams(-2, -2).apply { rightMargin = px(8) })
        }
    }

    /** Looks up songs: the typed text, or the chosen style (Popular = this week's most played). */
    private fun run() {
        val k = key()
        if (k.isEmpty()) return
        val q = search.text.toString().trim()
        val my = ++gen
        status.text = "Loading…"
        thread {
            var out: List<T>? = null
            var err = ""
            try {
                val sb = StringBuilder("https://api.jamendo.com/v3.0/tracks/?format=json&limit=50&imagesize=200&audioformat=mp32&audiodlformat=mp32&client_id=")
                sb.append(URLEncoder.encode(k, "UTF-8"))
                if (q.isNotEmpty()) sb.append("&search=").append(URLEncoder.encode(q, "UTF-8")).append("&order=relevance")
                else if (style == "Popular") sb.append("&order=popularity_week")
                else sb.append("&tags=").append(URLEncoder.encode(style.lowercase().replace(" ", ""), "UTF-8")).append("&order=popularity_week")
                val c = URL(sb.toString()).openConnection() as HttpURLConnection
                c.connectTimeout = 12_000; c.readTimeout = 20_000
                val j = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
                val hd = j.optJSONObject("headers")
                if (hd != null && hd.optString("status") != "success") err = hd.optString("error_message").ifEmpty { "Jamendo said no" }
                val arr = j.optJSONArray("results")
                val l = ArrayList<T>()
                if (arr != null) for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val stream = o.optString("audio")
                    if (stream.isEmpty()) continue
                    l.add(T(o.optString("id"), o.optString("name"), o.optString("artist_name"), o.optString("image"), stream,
                        o.optString("audiodownload"), o.optBoolean("audiodownload_allowed", true) && o.optString("audiodownload").isNotEmpty(), o.optInt("duration")))
                }
                out = l
            } catch (e: Exception) { err = "Could not reach the music service. Check the internet." }
            runOnUiThread {
                if (my != gen) return@runOnUiThread
                tracks = out ?: emptyList()
                (list.adapter as Adapter).notifyDataSetChanged()
                status.text = when {
                    err.isNotEmpty() && tracks.isEmpty() -> if (err.contains("client", true) || err.contains("key", true) || err.contains("invalid", true))
                        "The client id was not accepted. Clear it and paste it again." else err
                    tracks.isEmpty() -> "No songs found"
                    q.isNotEmpty() -> "${tracks.size} songs for \"$q\""
                    else -> style
                }
                if (err.isNotEmpty() && tracks.isEmpty() && err.contains("client", true)) prefs().edit().remove("jamendo_id").apply().also { refreshKeyBox() }
            }
        }
    }

    private fun play(i: Int) {
        if (tracks.isEmpty()) return
        MusicService.start(this, tracks.map { MusicService.Track(it.stream, it.title + " - " + it.artist + ".mp3", "audio/mpeg") }, i)
        startActivity(android.content.Intent(this, MusicActivity::class.java))
    }

    private fun download(t: T) {
        if (!t.dlOk) { Toast.makeText(this, "The artist did not allow downloading this song", Toast.LENGTH_LONG).show(); return }
        try {
            val safe = (t.title + " - " + t.artist).replace(Regex("[^A-Za-z0-9 ._-]"), "").trim().take(80).ifEmpty { "song" }
            val req = DownloadManager.Request(Uri.parse(t.dl))
                .setTitle(t.title).setDescription(t.artist)
                .setMimeType("audio/mpeg")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_MUSIC, "Vidro/$safe.mp3")
            (getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager).enqueue(req)
            Toast.makeText(this, "Downloading to Music/Vidro", Toast.LENGTH_SHORT).show()
        } catch (e: Exception) { Toast.makeText(this, "Could not start the download", Toast.LENGTH_LONG).show() }
    }

    private fun thumb(url: String, into: ImageView) {
        into.tag = url
        into.setImageDrawable(null)
        val b = thumbs[url]
        if (b != null) { into.setImageBitmap(b); return }
        if (url.isEmpty() || !thumbBusy.add(url)) return
        thread {
            val bm = YouTube.fetchBitmap(url)
            if (bm != null) thumbs[url] = bm
            thumbBusy.remove(url)
            h.post { (list.adapter as? Adapter)?.notifyDataSetChanged() }
        }
    }

    private inner class Adapter : BaseAdapter() {
        private inner class Row(val art: ImageView, val title: TextView, val sub: TextView, val dl: TextView)
        override fun getCount() = tracks.size
        override fun getItem(i: Int) = tracks[i]
        override fun getItemId(i: Int) = i.toLong()
        override fun getView(i: Int, cv: View?, parent: ViewGroup?): View {
            val row: Row
            val v: View
            if (cv == null) {
                val art = ImageView(this@MusicOnlineActivity).apply { scaleType = ImageView.ScaleType.CENTER_CROP; background = rounded(Color.parseColor("#2C2C2E"), 10); clipToOutline = true }
                val title = TextView(this@MusicOnlineActivity).apply { textSize = 15f; setTextColor(Color.WHITE); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END }
                val sub = TextView(this@MusicOnlineActivity).apply { textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END }
                val dl = TextView(this@MusicOnlineActivity).apply {
                    text = "⬇"; textSize = 20f; setTextColor(cGreen); gravity = Gravity.CENTER
                    setPadding(px(10), px(6), px(10), px(6))
                }
                val r = LinearLayout(this@MusicOnlineActivity).apply {
                    gravity = Gravity.CENTER_VERTICAL
                    background = rounded(cCard, 14)
                    setPadding(px(10), px(10), px(8), px(10))
                    addView(art, LinearLayout.LayoutParams(px(52), px(52)).apply { rightMargin = px(12) })
                    addView(LinearLayout(this@MusicOnlineActivity).apply { orientation = LinearLayout.VERTICAL; addView(title); addView(sub) }, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(dl)
                }
                val frame = LinearLayout(this@MusicOnlineActivity).apply { setPadding(0, px(4), 0, px(4)); addView(r, LinearLayout.LayoutParams(-1, -2)) }
                row = Row(art, title, sub, dl)
                frame.tag = row
                v = frame
            } else { v = cv; row = cv.tag as Row }
            val t = tracks[i]
            row.title.text = t.title
            row.sub.text = t.artist + if (t.secs > 0) "  •  %d:%02d".format(t.secs / 60, t.secs % 60) else ""
            row.dl.alpha = if (t.dlOk) 1f else 0.3f
            row.dl.setOnClickListener { download(t) }
            thumb(t.image, row.art)
            return v
        }
    }
}
