package com.shamar.videosaver

import android.Manifest
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.BaseAdapter
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.concurrent.thread

/**
 * Music home: every song on the phone (including the audio saved by Vidro) in one list.
 * Search by song or singer, tap to play, Play all / Shuffle, and a small "now playing" bar at the bottom.
 * Same dark look and green accent as the rest of the app.
 */
class MusicLibraryActivity : AppCompatActivity() {
    private class Song(val uri: String, val title: String, val artist: String, val durMs: Long, val name: String, val mime: String)

    private val h = Handler(Looper.getMainLooper())
    private val cBg = Color.BLACK
    private val cCard = Color.parseColor("#1C1C1E")
    private val cSub = Color.parseColor("#8E8E93")
    private val cGreen = Color.parseColor("#34C759")

    private var all: List<Song> = emptyList()
    private var shown: List<Song> = emptyList()
    private lateinit var list: ListView
    private lateinit var count: TextView
    private lateinit var empty: TextView
    private lateinit var allowBtn: TextView
    private lateinit var search: EditText
    private lateinit var miniBar: LinearLayout
    private lateinit var miniTitle: TextView
    private lateinit var miniSub: TextView
    private lateinit var miniPlay: ImageView
    private var lastPlayingUri = ""

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun rounded(c: Int, r: Int) = GradientDrawable().apply { setColor(c); cornerRadius = px(r).toFloat() }
    private fun dur(ms: Long): String { val s = (ms / 1000).toInt(); return "%d:%02d".format(s / 60, s % 60) }

    private fun pill(t: String, fill: Int, fg: Int, onClick: () -> Unit) = TextView(this).apply {
        text = t; textSize = 15f; setTextColor(fg); setTypeface(typeface, Typeface.BOLD)
        gravity = Gravity.CENTER
        background = rounded(fill, 14)
        setPadding(px(14), px(12), px(14), px(12))
        setOnClickListener { onClick() }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (MusicGate.block(this)) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg

        val top = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(10), px(16), px(6))
            addView(TextView(this@MusicLibraryActivity).apply {
                text = "‹"; textSize = 32f; setTextColor(Color.WHITE); setPadding(px(6), 0, px(14), px(4)); setOnClickListener { finish() }
            })
            addView(TextView(this@MusicLibraryActivity).apply {
                text = "Music"; textSize = 22f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }

        search = EditText(this).apply {
            hint = "Search songs or singers"
            setHintTextColor(Color.parseColor("#636366")); setTextColor(Color.WHITE); textSize = 15f
            setSingleLine(true)
            background = rounded(cCard, 14)
            setPadding(px(16), px(12), px(16), px(12))
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) { applyFilter() }
            })
        }

        val discover = pill("🎵  Search music online  •  YouTube, no sign-up", Color.parseColor("#12301F"), cGreen) {
            startActivity(Intent(this, MusicOnlineActivity::class.java))
        }

        val actions = LinearLayout(this).apply {
            addView(pill("▶  Play all", cGreen, Color.parseColor("#04220F")) { playFrom(0, false) }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(pill("Shuffle", cCard, Color.WHITE) { playFrom(0, true) }, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(10) })
        }

        count = TextView(this).apply { textSize = 13f; setTextColor(cSub); setPadding(px(4), px(14), px(4), px(6)) }

        list = ListView(this).apply {
            divider = null
            dividerHeight = 0
            setBackgroundColor(cBg)
            selector = android.graphics.drawable.ColorDrawable(Color.TRANSPARENT)
            adapter = Adapter()
            setOnItemClickListener { _, _, i, _ -> playFrom(i, false) }
        }

        empty = TextView(this).apply {
            textSize = 15f; setTextColor(cSub); gravity = Gravity.CENTER
            setPadding(px(30), px(60), px(30), px(16)); visibility = View.GONE
        }
        allowBtn = pill("Allow access to music", cGreen, Color.parseColor("#04220F")) { askPermission() }.apply { visibility = View.GONE }

        miniTitle = TextView(this).apply {
            textSize = 15f; setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD); maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        miniSub = TextView(this).apply { textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END }
        miniPlay = ImageView(this).apply {
            setImageResource(R.drawable.ic_pause); setColorFilter(Color.BLACK)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(px(10), px(10), px(10), px(10))
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.WHITE) }
            setOnClickListener { MusicService.send(this@MusicLibraryActivity, "toggle") }
        }
        miniBar = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(cCard, 16)
            setPadding(px(16), px(10), px(12), px(10))
            visibility = View.GONE
            addView(LinearLayout(this@MusicLibraryActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(miniTitle); addView(miniSub)
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(miniPlay, LinearLayout.LayoutParams(px(44), px(44)))
            setOnClickListener { startActivity(Intent(this@MusicLibraryActivity, MusicActivity::class.java)) }
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(top, LinearLayout.LayoutParams(-1, -2))
            addView(LinearLayout(this@MusicLibraryActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(16), 0, px(16), 0)
                addView(search, LinearLayout.LayoutParams(-1, -2))
                addView(discover, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(12) })
                addView(actions, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
                addView(count, LinearLayout.LayoutParams(-1, -2))
            }, LinearLayout.LayoutParams(-1, -2))
            addView(list, LinearLayout.LayoutParams(-1, 0, 1f).apply { setMargins(px(16), 0, px(16), 0) })
            addView(empty, LinearLayout.LayoutParams(-1, -2))
            addView(allowBtn, LinearLayout.LayoutParams(-1, -2).apply { setMargins(px(16), 0, px(16), px(16)) })
            addView(miniBar, LinearLayout.LayoutParams(-1, -2).apply { setMargins(px(12), px(6), px(12), px(12)) })
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            v.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }
        setContentView(root)
    }

    private val perm get() = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO else Manifest.permission.READ_EXTERNAL_STORAGE
    private fun hasPerm() = checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED
    private fun askPermission() { requestPermissions(arrayOf(perm), 77) }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        load()
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
        load()
        h.post(tick)
    }

    override fun onPause() { h.removeCallbacks(tick); super.onPause() }

    private fun load() {
        if (!hasPerm()) {
            all = emptyList(); applyFilter()
            empty.text = "Allow Vidro to see the music on your phone, then every song shows here."
            empty.visibility = View.VISIBLE; allowBtn.visibility = View.VISIBLE
            return
        }
        allowBtn.visibility = View.GONE
        thread {
            val out = ArrayList<Song>()
            try {
                val base = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                val cols = arrayOf(MediaStore.Audio.Media._ID, MediaStore.Audio.Media.TITLE, MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.DURATION, MediaStore.Audio.Media.DISPLAY_NAME, MediaStore.Audio.Media.MIME_TYPE)
                // songs only: no ringtones, alarms or very short sounds
                val sel = "${MediaStore.Audio.Media.IS_RINGTONE}=0 AND ${MediaStore.Audio.Media.IS_NOTIFICATION}=0 AND " +
                    "${MediaStore.Audio.Media.IS_ALARM}=0 AND ${MediaStore.Audio.Media.DURATION}>=20000"
                contentResolver.query(base, cols, sel, null, "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC")?.use { c ->
                    while (c.moveToNext() && out.size < 5000) {
                        val file = c.getString(4).orEmpty()
                        val ext = file.substringAfterLast('.', "mp3")
                        val title = c.getString(1).orEmpty().ifBlank { file.substringBeforeLast('.') }
                        val artist = c.getString(2).orEmpty().let { if (it.startsWith("<unknown")) "" else it }
                        out.add(Song(ContentUris.withAppendedId(base, c.getLong(0)).toString(), title, artist, c.getLong(3),
                            "$title.$ext", c.getString(5).orEmpty().ifBlank { "audio/mpeg" }))
                    }
                }
            } catch (e: Exception) { }
            runOnUiThread { all = out; applyFilter() }
        }
    }

    private fun applyFilter() {
        val q = search.text.toString().trim().lowercase()
        shown = if (q.isEmpty()) all else all.filter { it.title.lowercase().contains(q) || it.artist.lowercase().contains(q) }
        (list.adapter as Adapter).notifyDataSetChanged()
        count.text = if (q.isEmpty()) "${all.size} songs" else "${shown.size} of ${all.size} songs"
        if (hasPerm()) {
            empty.text = if (all.isEmpty()) "No songs found on this phone yet. Songs you save or download will show here."
                else "No song matches \"$q\""
            empty.visibility = if (shown.isEmpty()) View.VISIBLE else View.GONE
        }
    }

    private fun playFrom(i: Int, shuffle: Boolean) {
        if (shown.isEmpty()) return
        val q = if (shuffle) shown.shuffled() else shown
        val at = if (shuffle) 0 else i.coerceIn(0, q.size - 1)
        MusicService.start(this, q.map { MusicService.Track(it.uri, it.name, it.mime) }, at)
        lastPlayingUri = ""
        h.postDelayed({ tick.run() }, 300)
    }

    /** Keeps the bottom "now playing" bar and the highlighted song up to date. */
    private val tick = object : Runnable {
        override fun run() {
            val s = MusicService.inst
            val t = s?.current
            if (s == null || t == null) {
                miniBar.visibility = View.GONE
            } else {
                miniBar.visibility = View.VISIBLE
                miniTitle.text = t.title
                miniSub.text = if (s.playing) "Playing  •  tap to open" else "Paused  •  tap to open"
                miniPlay.setImageResource(if (s.playing) R.drawable.ic_pause else R.drawable.ic_play)
                if (lastPlayingUri != t.uri) { lastPlayingUri = t.uri; (list.adapter as Adapter).notifyDataSetChanged() }
            }
            h.postDelayed(this, 700)
        }
    }

    private inner class Adapter : BaseAdapter() {
        private inner class Row(val root: LinearLayout, val title: TextView, val sub: TextView, val time: TextView)

        override fun getCount() = shown.size
        override fun getItem(i: Int) = shown[i]
        override fun getItemId(i: Int) = i.toLong()

        override fun getView(i: Int, cv: View?, parent: ViewGroup?): View {
            val row: Row
            val v: View
            if (cv == null) {
                val title = TextView(this@MusicLibraryActivity).apply {
                    textSize = 15f; setTextColor(Color.WHITE); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                }
                val sub = TextView(this@MusicLibraryActivity).apply {
                    textSize = 12f; setTextColor(cSub); maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                }
                val time = TextView(this@MusicLibraryActivity).apply { textSize = 12f; setTextColor(cSub); setPadding(px(10), 0, 0, 0) }
                val r = LinearLayout(this@MusicLibraryActivity).apply {
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(14), px(12), px(14), px(12))
                    addView(LinearLayout(this@MusicLibraryActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        addView(title); addView(sub)
                    }, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(time)
                }
                val frame = LinearLayout(this@MusicLibraryActivity).apply {
                    setPadding(0, px(4), 0, px(4))
                    addView(r, LinearLayout.LayoutParams(-1, -2))
                }
                row = Row(r, title, sub, time)
                frame.tag = row
                v = frame
            } else { v = cv; row = cv.tag as Row }
            val s = shown[i]
            val now = MusicService.queue.getOrNull(MusicService.index)?.uri == s.uri && MusicService.inst != null
            row.title.text = s.title
            row.title.setTextColor(if (now) cGreen else Color.WHITE)
            row.sub.text = s.artist.ifEmpty { "Unknown singer" }
            row.time.text = dur(s.durMs)
            row.root.background = rounded(cCard, 14)
            return v
        }
    }
}
