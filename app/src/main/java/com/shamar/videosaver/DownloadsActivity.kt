package com.shamar.videosaver

import android.app.AlertDialog
import android.content.ContentUris
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.BaseAdapter
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/** Private vault on / off (off for now; the code stays for later). */
const val VAULT_ON = true

class FileItem(val uri: Uri, val name: String, val size: Long, val mime: String, val folder: String = "")

class DownloadsActivity : AppCompatActivity() {
    private var files: List<FileItem> = emptyList()
    private var rows: List<Any> = emptyList()
    private val thumbs = ConcurrentHashMap<String, Bitmap>()
    private val thumbBusy = ConcurrentHashMap.newKeySet<String>()
    private val thumbFailed = ConcurrentHashMap.newKeySet<String>()
    private lateinit var adapter: BaseAdapter
    private lateinit var empty: TextView
    private val h = Handler(Looper.getMainLooper())
    private var lastRunning = -1
    private val selected = LinkedHashSet<String>()
    private lateinit var normalBar: LinearLayout
    private lateinit var selectBar: LinearLayout
    private lateinit var selCount: TextView
    private lateinit var hint: TextView
    private var visibleFiles: List<FileItem> = emptyList()
    private var query = ""
    private var sortMode = 0           // 0 newest, 1 oldest, 2 name, 3 largest
    private var folderFilter = ""      // "" = all
    private var lastFolders: List<String> = emptyList()
    private lateinit var chips: LinearLayout
    private lateinit var chipScroll: android.widget.HorizontalScrollView
    private lateinit var sortBtn: TextView
    private val sortNames = listOf("Newest", "Oldest", "Name", "Largest")

    // same look as the Vidro home screen: cream page, white cards, green accent
    private val cBg = Color.parseColor("#F4F1EA")
    private val cCard = Color.parseColor("#FFFFFF")
    private val cSel = Color.parseColor("#DCEFE7")
    private val cAccent = Color.parseColor("#0F9D6E")
    private val cSub = Color.parseColor("#6B756F")
    private val cText = Color.parseColor("#16231E")
    private val cLine = Color.parseColor("#E4E0D6")
    private val cChip = Color.parseColor("#EDE9DF")

    private val tick = object : Runnable {
        override fun run() {
            val running = Store.downloads.count { it.state == 0 }
            if (running != lastRunning) {
                lastRunning = running
                loadFiles()
            }
            rebuild()
            h.postDelayed(this, 1000)
        }
    }

    private fun rounded(fill: Int, radiusDp: Float, stroke: Int = 0): android.graphics.drawable.GradientDrawable {
        val dp = resources.displayMetrics.density
        return android.graphics.drawable.GradientDrawable().apply {
            setColor(fill)
            cornerRadius = radiusDp * dp
            if (stroke != 0) setStroke((1.5f * dp).toInt(), stroke)
        }
    }

    private fun updateBar() {
        val sel = selected.isNotEmpty()
        normalBar.visibility = if (sel) View.GONE else View.VISIBLE
        selectBar.visibility = if (sel) View.VISIBLE else View.GONE
        hint.visibility = if (sel) View.GONE else View.VISIBLE
        selCount.text = "${selected.size} selected"
    }

    private fun toggle(f: FileItem) {
        val k = f.uri.toString()
        if (!selected.add(k)) selected.remove(k)
        updateBar()
        adapter.notifyDataSetChanged()
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (selected.isNotEmpty()) {
            selected.clear()
            updateBar()
            adapter.notifyDataSetChanged()
        } else super.onBackPressed()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        androidx.core.view.WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true
        }
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()

        fun iconBtn(res: Int, desc: String, onClick: () -> Unit) = ImageView(this).apply {
            setImageResource(res)
            setColorFilter(cText)
            contentDescription = desc
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(cCard, 12f, cLine)
            setOnClickListener { onClick() }
        }
        fun lp() = LinearLayout.LayoutParams(px(35), px(35)).apply { setMargins(px(4), 0, px(4), 0) }

        // normal top bar: back icon + title
        val title = TextView(this).apply {
            text = "Downloads"
            textSize = 18f
            setTextColor(cText)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setPadding(px(8), 0, 0, 0)
        }
        normalBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(iconBtn(R.drawable.ic_back, "Back") { finish() }, lp())
            addView(title)
        }
        // selection top bar: close, count, select all, delete
        selCount = TextView(this).apply {
            textSize = 16f
            setTextColor(cText)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setPadding(px(8), 0, 0, 0)
        }
        selectBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            addView(iconBtn(R.drawable.ic_close, "Cancel") {
                selected.clear(); updateBar(); adapter.notifyDataSetChanged()
            }, lp())
            addView(selCount, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(iconBtn(R.drawable.ic_select_all, "Select all") {
                if (visibleFiles.isNotEmpty() && visibleFiles.all { selected.contains(it.uri.toString()) }) selected.clear()
                else visibleFiles.forEach { selected.add(it.uri.toString()) }
                updateBar(); adapter.notifyDataSetChanged()
            }, lp())
            addView(iconBtn(R.drawable.ic_tools, "Video tools") { toolsSelected() }, lp())
            if (VAULT_ON) addView(iconBtn(R.drawable.ic_lock, "Move to vault") { moveToVault() }, lp())
            addView(iconBtn(R.drawable.ic_share, "Share") { shareSelected() }, lp())
            addView(iconBtn(R.drawable.ic_delete, "Delete") { confirmDeleteSelected() }, lp())
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(8), px(8), px(8), px(4))
            addView(normalBar)
            addView(selectBar)
        }
        hint = TextView(this).apply {
            text = "Tap to play • Hold to select, then share or delete"
            textSize = 12f
            setTextColor(cSub)
            setPadding(px(16), px(2), px(16), px(8))
        }
        val searchBox = android.widget.EditText(this).apply {
            hint = "Search downloads"
            setHintTextColor(cSub)
            setTextColor(cText)
            textSize = 14f
            setSingleLine()
            background = rounded(cCard, 12f, cLine)
            setPadding(px(14), 0, px(14), 0)
            addTextChangedListener(object : android.text.TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
                override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: android.text.Editable?) {
                    query = s?.toString()?.trim() ?: ""
                    rebuild()
                }
            })
        }
        sortBtn = TextView(this).apply {
            text = "Sort: " + sortNames[0]
            textSize = 13f
            gravity = Gravity.CENTER
            setTextColor(cText)
            background = rounded(cCard, 12f, cLine)
            setPadding(px(12), 0, px(12), 0)
            setOnClickListener {
                sortMode = (sortMode + 1) % sortNames.size
                text = "Sort: " + sortNames[sortMode]
                rebuild()
            }
        }
        val searchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(12), px(2), px(12), px(6))
            addView(searchBox, LinearLayout.LayoutParams(0, px(34), 1f).apply { rightMargin = px(8) })
            addView(sortBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, px(34)))
        }
        chips = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(px(12), 0, px(12), px(6))
        }
        chipScroll = android.widget.HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            visibility = View.GONE
            addView(chips)
        }
        empty = TextView(this).apply {
            text = "No downloads yet"
            textSize = 14f
            setTextColor(cSub)
            gravity = Gravity.CENTER
            setPadding(px(16), px(38), px(16), px(16))
            visibility = View.GONE
        }

        adapter = object : BaseAdapter() {
            override fun getCount() = rows.size
            override fun getItem(i: Int) = rows[i]
            override fun getItemId(i: Int) = i.toLong()
            override fun getView(i: Int, cv: View?, parent: ViewGroup?): View {
                val r = rows[i]
                val isSel = r is FileItem && selected.contains(r.uri.toString())
                val row = LinearLayout(this@DownloadsActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(10), px(10), px(12), px(10))
                    background = if (isSel) rounded(cSel, 12f, cAccent) else rounded(cCard, 12f, cLine)
                }
                fun thumbView() = ImageView(this@DownloadsActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    background = rounded(cChip, 10f)
                    outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
                    clipToOutline = true
                }
                if (r is Dl) {
                    val img = thumbView()
                    if (r.thumb.isNotEmpty()) {
                        val bmp = thumbs[r.thumb]
                        if (bmp != null) img.setImageBitmap(bmp) else loadUrlThumb(r.thumb)
                    }
                    val col = LinearLayout(this@DownloadsActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(px(12), 0, 0, 0)
                    }
                    col.addView(TextView(this@DownloadsActivity).apply {
                        text = r.name
                        textSize = 14f
                        maxLines = 2
                        setTextColor(cText)
                        ellipsize = android.text.TextUtils.TruncateAt.END
                        setTypeface(typeface, android.graphics.Typeface.BOLD)
                    })
                    if (r.state == 0) {
                        if (r.sub.isNotEmpty()) col.addView(TextView(this@DownloadsActivity).apply {
                            text = r.sub
                            textSize = 11f
                            setTextColor(cSub)
                        })
                        col.addView(android.widget.ProgressBar(this@DownloadsActivity, null,
                            android.R.attr.progressBarStyleHorizontal).apply {
                            max = 100
                            if (r.percent >= 0) { isIndeterminate = false; progress = r.percent }
                            else isIndeterminate = true
                            val green = android.content.res.ColorStateList.valueOf(cAccent)
                            progressTintList = green
                            indeterminateTintList = green
                            progressBackgroundTintList = android.content.res.ColorStateList.valueOf(cChip)
                        }, LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
                        col.addView(TextView(this@DownloadsActivity).apply {
                            val body = if (r.paused) "Paused" else r.text
                            // some download paths already start their text with the percent: show it only once
                            text = (if (r.percent >= 0 && !body.startsWith("${r.percent}%")) "${r.percent}% • " else "") + body
                            textSize = 12f
                            setTextColor(if (r.paused) Color.parseColor("#B7791F") else cSub)
                        })
                        fun action(res: Int, label: String, fill: Int, onTap: () -> Unit) =
                            LinearLayout(this@DownloadsActivity).apply {
                                orientation = LinearLayout.HORIZONTAL
                                gravity = Gravity.CENTER
                                setPadding(px(6), px(8), px(6), px(8))
                                background = rounded(fill, 10f)
                                addView(ImageView(this@DownloadsActivity).apply {
                                    setImageResource(res)
                                    setColorFilter(Color.WHITE)
                                }, LinearLayout.LayoutParams(px(16), px(16)))
                                addView(TextView(this@DownloadsActivity).apply {
                                    text = label
                                    textSize = 12f
                                    maxLines = 1
                                    setSingleLine()
                                    setTextColor(Color.WHITE)
                                    setPadding(px(4), 0, 0, 0)
                                })
                                // act on touch-down: the list refreshes every second and would drop a normal tap
                                setOnTouchListener { _, e ->
                                    if (e.action == android.view.MotionEvent.ACTION_DOWN) onTap()
                                    true
                                }
                            }
                        col.addView(LinearLayout(this@DownloadsActivity).apply {
                            orientation = LinearLayout.HORIZONTAL
                            setPadding(0, px(8), 0, 0)
                            addView(action(
                                if (r.paused) R.drawable.ic_play else R.drawable.ic_pause,
                                if (r.paused) "Resume" else "Pause",
                                Color.parseColor("#3B4A43")
                            ) { r.pause(!r.paused); rebuild() },
                                LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                                    .apply { rightMargin = px(6) })
                            addView(action(R.drawable.ic_close, "Cancel", Color.parseColor("#C0392B")) {
                                confirmCancel(r)
                            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                        })
                    } else {
                        col.addView(TextView(this@DownloadsActivity).apply {
                            text = r.text + "\nTap to remove"
                            textSize = 12f
                            setTextColor(Color.parseColor("#C0392B"))
                        })
                        val again = r.retry
                        if (again != null) {
                            col.addView(TextView(this@DownloadsActivity).apply {
                                text = "Retry"
                                textSize = 13f
                                gravity = Gravity.CENTER
                                setTextColor(Color.WHITE)
                                setTypeface(typeface, android.graphics.Typeface.BOLD)
                                setPadding(px(10), px(9), px(10), px(9))
                                background = rounded(cAccent, 10f)
                                // act on touch-down: the list refreshes every second and would drop a normal tap
                                setOnTouchListener { _, e ->
                                    if (e.action == android.view.MotionEvent.ACTION_DOWN) {
                                        Store.downloads.remove(r)
                                        again()
                                        rebuild()
                                    }
                                    true
                                }
                            }, LinearLayout.LayoutParams(
                                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
                            ).apply { topMargin = px(8) })
                        }
                    }
                    row.addView(img, LinearLayout.LayoutParams(px(88), px(50)))
                    row.addView(col, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                } else if (r is FileItem) {
                    val img = thumbView()
                    val key = r.uri.toString()
                    val bmp = thumbs[key]
                    if (bmp != null) img.setImageBitmap(bmp) else loadThumb(r)
                    val col = LinearLayout(this@DownloadsActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(px(12), 0, px(8), 0)
                        addView(TextView(this@DownloadsActivity).apply {
                            text = r.name
                            textSize = 14f
                            maxLines = 2
                            ellipsize = android.text.TextUtils.TruncateAt.END
                            setTextColor(cText)
                            setTypeface(typeface, android.graphics.Typeface.BOLD)
                        })
                        addView(TextView(this@DownloadsActivity).apply {
                            text = String.format("%.1f MB", r.size / 1048576.0)
                            textSize = 12f
                            setTextColor(cSub)
                        })
                    }
                    row.addView(img, LinearLayout.LayoutParams(px(88), px(50)))
                    row.addView(col, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                    if (selected.isNotEmpty()) {
                        val box = ImageView(this@DownloadsActivity).apply {
                            scaleType = ImageView.ScaleType.CENTER
                            if (isSel) {
                                setImageResource(R.drawable.ic_check)
                                background = rounded(cAccent, 13f)
                            } else {
                                background = rounded(Color.TRANSPARENT, 13f, cLine)
                            }
                        }
                        row.addView(box, LinearLayout.LayoutParams(px(26), px(26)))
                    }
                }
                return row
            }
        }

        val lv = ListView(this)
        lv.adapter = adapter
        lv.divider = android.graphics.drawable.ColorDrawable(Color.TRANSPARENT)
        lv.dividerHeight = px(8)
        lv.setPadding(px(12), px(4), px(12), px(12))
        lv.clipToPadding = false
        lv.selector = android.graphics.drawable.ColorDrawable(Color.TRANSPARENT)
        lv.setOnItemClickListener { _, _, i, _ ->
            val r = rows.getOrNull(i) ?: return@setOnItemClickListener
            if (r is FileItem) {
                if (selected.isNotEmpty()) toggle(r) else play(r)
            } else if (r is Dl && r.state == 2) {
                Store.downloads.remove(r)
                rebuild()
            }
        }
        lv.setOnItemLongClickListener { _, _, i, _ ->
            val r = rows.getOrNull(i)
            if (r is FileItem) toggle(r)
            true
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(bar)
            addView(hint)
            addView(searchRow)
            addView(chipScroll)
            addView(empty)
            addView(lv, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        }
        setContentView(root)
        updateBar()
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
        if (!requireLicense()) return
        License.refreshIfDue(this, 15_000)
        License.watch(this)
        lastRunning = -1
        h.post(tick)
    }

    override fun onPause() {
        super.onPause()
        License.unwatch()
        h.removeCallbacks(tick)
    }

    private fun loadFiles() {
        val list = ArrayList<FileItem>()
        val proj = arrayOf(
            MediaStore.Downloads._ID,
            MediaStore.Downloads.DISPLAY_NAME,
            MediaStore.Downloads.SIZE,
            MediaStore.Downloads.MIME_TYPE,
            MediaStore.Downloads.RELATIVE_PATH
        )
        try {
            contentResolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI, proj,
                MediaStore.Downloads.RELATIVE_PATH + " LIKE ?",
                arrayOf("%Download/VideoSaver%"),
                MediaStore.Downloads.DATE_ADDED + " DESC"
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    list.add(
                        FileItem(
                            ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, id),
                            c.getString(1) ?: "video",
                            c.getLong(2),
                            c.getString(3) ?: "video/*",
                            (c.getString(4) ?: "").replace('\\', '/').substringAfter("VideoSaver", "").trim('/')
                        )
                    )
                }
            }
        } catch (e: Exception) {
        }
        files = list
        val alive = list.map { it.uri.toString() }.toSet()
        if (selected.retainAll(alive)) h.post { updateBar() }
    }

    private fun rebuild() {
        val r = ArrayList<Any>()
        r.addAll(Store.downloads.filter { it.state != 1 }.reversed())
        // the half-written file of a running download is already in MediaStore: show only the progress row
        val busy = Store.downloads.filter { it.state == 0 && it.uri.isNotEmpty() }.map { it.uri }.toSet()
        val folders = files.map { it.folder }.filter { it.isNotEmpty() }.distinct().sorted()
        if (folders != lastFolders) {
            lastFolders = folders
            if (folderFilter.isNotEmpty() && !folders.contains(folderFilter)) folderFilter = ""
            drawChips()
        }
        var vis = files.filter { !busy.contains(it.uri.toString()) }
        if (folderFilter.isNotEmpty()) vis = vis.filter { it.folder == folderFilter }
        if (query.isNotEmpty()) vis = vis.filter { it.name.contains(query, ignoreCase = true) }
        vis = when (sortMode) {
            1 -> vis.reversed()
            2 -> vis.sortedBy { it.name.lowercase() }
            3 -> vis.sortedByDescending { it.size }
            else -> vis
        }
        visibleFiles = vis
        r.addAll(vis)
        rows = r
        empty.text = if (files.isNotEmpty() && vis.isEmpty()) "No matching downloads" else "No downloads yet"
        empty.visibility = if (r.isEmpty()) View.VISIBLE else View.GONE
        adapter.notifyDataSetChanged()
    }

    private fun loadThumb(f: FileItem) {
        val key = f.uri.toString()
        if (thumbs.containsKey(key) || thumbFailed.contains(key) || !thumbBusy.add(key)) return
        thread {
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(this, f.uri)
                val fr = r.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: r.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                if (fr != null) {
                    val w = 160
                    val ht = (fr.height * w / fr.width.coerceAtLeast(1)).coerceAtLeast(1)
                    thumbs[key] = Bitmap.createScaledBitmap(fr, w, ht, true)
                } else {
                    thumbFailed.add(key)
                }
            } catch (e: Exception) {
                thumbFailed.add(key)
            } finally {
                try { r.release() } catch (e: Exception) { }
                thumbBusy.remove(key)
            }
            runOnUiThread { adapter.notifyDataSetChanged() }
        }
    }

    private fun loadUrlThumb(url: String) {
        if (thumbs.containsKey(url) || thumbFailed.contains(url) || !thumbBusy.add(url)) return
        thread {
            val b = YouTube.fetchBitmap(url)
            if (b != null) thumbs[url] = b else thumbFailed.add(url)
            thumbBusy.remove(url)
            runOnUiThread { adapter.notifyDataSetChanged() }
        }
    }

    private fun play(f: FileItem) {
        // the list on screen is the play order: when one ends, the next one plays
        val q = visibleFiles.filter { it.mime.startsWith("audio/") || it.mime.startsWith("video/") }
        val at = q.indexOfFirst { it.uri == f.uri }.coerceAtLeast(0)
        if (f.mime.startsWith("audio/")) {
            MusicService.start(this, q.map { MusicService.Track(it.uri.toString(), it.name, it.mime) }, at)
            startActivity(Intent(this, MusicActivity::class.java))
            return
        }
        startActivity(Intent(this, PlayerActivity::class.java)
            .putExtra("uri", f.uri.toString())
            .putExtra("name", f.name)
            .putExtra("mime", f.mime)
            .putExtra("q_uris", q.map { it.uri.toString() }.toTypedArray())
            .putExtra("q_names", q.map { it.name }.toTypedArray())
            .putExtra("q_mimes", q.map { it.mime }.toTypedArray())
            .putExtra("q_at", at))
    }

    private fun drawChips() {
        chips.removeAllViews()
        chipScroll.visibility = if (lastFolders.isEmpty()) View.GONE else View.VISIBLE
        val dp = resources.displayMetrics.density
        fun chip(label: String, value: String) {
            val on = folderFilter == value
            chips.addView(TextView(this).apply {
                text = label
                textSize = 13f
                gravity = Gravity.CENTER
                setTextColor(if (on) Color.WHITE else cText)
                background = if (on) rounded(cAccent, 18f) else rounded(cCard, 18f, cLine)
                setPadding((14 * dp).toInt(), 0, (14 * dp).toInt(), 0)
                setOnClickListener { folderFilter = value; drawChips(); rebuild() }
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (34 * dp).toInt()).apply {
                rightMargin = (8 * dp).toInt()
            })
        }
        chip("All", "")
        lastFolders.forEach { chip(it, it) }
    }

    private fun shareSelected() {
        val items = files.filter { selected.contains(it.uri.toString()) }
        if (items.isEmpty()) return
        val i = if (items.size == 1) {
            Intent(Intent.ACTION_SEND).setType(items[0].mime).putExtra(Intent.EXTRA_STREAM, items[0].uri)
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).setType("*/*")
                .putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(items.map { it.uri }))
        }
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            startActivity(Intent.createChooser(i, "Share"))
        } catch (e: Exception) {
            Toast.makeText(this, "Could not share", Toast.LENGTH_LONG).show()
        }
    }

    /** WhatsApp status parts / smaller file / GIF for one selected video. */
    private fun toolsSelected() {
        val f = files.firstOrNull { selected.contains(it.uri.toString()) } ?: return
        if (!f.mime.startsWith("video/")) { Toast.makeText(this, "Select a video", Toast.LENGTH_SHORT).show(); return }
        val names = arrayOf("WhatsApp status (30 sec parts)", "Make it smaller", "Make a GIF (first 6 sec)")
        android.app.AlertDialog.Builder(this).setTitle("Video tools")
            .setItems(names) { _, i ->
                Tools.run(this, f.uri, f.name, listOf("status", "small", "gif")[i]) { selected.clear(); loadFiles(); rebuild(); updateBar() }
            }.show()
    }

    /** Moves the selected files into the private vault (app storage, not shown in the gallery). */
    private fun moveToVault() {
        val items = files.filter { selected.contains(it.uri.toString()) }
        if (items.isEmpty()) return
        darkConfirm(
            if (items.size == 1) "Move to private vault?" else "Move ${items.size} files to private vault?",
            "They will be hidden from the gallery. Open them from Settings > Private vault.",
            "Move", "Cancel"
        ) {
            thread {
                var ok = 0
                for (f in items) if (Vault.add(this, f.uri, f.name)) {
                    try { contentResolver.delete(f.uri, null, null) } catch (e: Exception) { }
                    ok++
                }
                runOnUiThread {
                    selected.clear(); loadFiles(); rebuild(); updateBar()
                    Toast.makeText(this, "Moved $ok to vault", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun confirmCancel(r: Dl) {
        darkConfirm("Cancel this download?", r.name, "Cancel download", "Keep") {
            r.cancelled = true
            Store.downloads.remove(r)
            rebuild()
        }
    }

    private fun confirmDeleteSelected() {
        val items = files.filter { selected.contains(it.uri.toString()) }
        if (items.isEmpty()) return
        darkConfirm(
            if (items.size == 1) "Delete this video?" else "Delete ${items.size} videos?",
            if (items.size == 1) items[0].name else "They will be removed from your phone.",
            "Delete", "Cancel"
        ) {
            thread {
                var failed = 0
                for (f in items) {
                    try {
                        contentResolver.delete(f.uri, null, null)
                    } catch (e: Exception) {
                        failed++
                    }
                }
                runOnUiThread {
                    selected.clear()
                    loadFiles()
                    rebuild()
                    updateBar()
                    if (failed > 0) Toast.makeText(this, "Could not delete $failed file(s)", Toast.LENGTH_LONG).show()
                }
            }
        }
    }
}
