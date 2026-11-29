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

class FileItem(val uri: Uri, val name: String, val size: Long, val mime: String)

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

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()

        val back = Button(this).apply {
            text = "◀ Back"
            setAllCaps(false)
            setOnClickListener { finish() }
        }
        val title = TextView(this).apply {
            text = "Downloads"
            textSize = 18f
            setPadding(px(8), 0, 0, 0)
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(4), px(4), px(4), px(4))
            addView(back)
            addView(title)
        }
        val hint = TextView(this).apply {
            text = "Tap to play • Long-press to delete"
            textSize = 12f
            setPadding(px(16), px(2), px(16), px(8))
        }
        empty = TextView(this).apply {
            text = "No downloads yet"
            textSize = 16f
            gravity = Gravity.CENTER
            setPadding(px(16), px(48), px(16), px(16))
            visibility = View.GONE
        }

        adapter = object : BaseAdapter() {
            override fun getCount() = rows.size
            override fun getItem(i: Int) = rows[i]
            override fun getItemId(i: Int) = i.toLong()
            override fun getView(i: Int, cv: View?, parent: ViewGroup?): View {
                val r = rows[i]
                val row = LinearLayout(this@DownloadsActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(16), px(8), px(16), px(8))
                }
                if (r is Dl) {
                    val img = ImageView(this@DownloadsActivity).apply {
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        setBackgroundColor(Color.DKGRAY)
                    }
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
                        ellipsize = android.text.TextUtils.TruncateAt.END
                        setTypeface(typeface, android.graphics.Typeface.BOLD)
                    })
                    if (r.state == 0) {
                        if (r.sub.isNotEmpty()) col.addView(TextView(this@DownloadsActivity).apply {
                            text = r.sub
                            textSize = 11f
                            setTextColor(Color.GRAY)
                        })
                        col.addView(android.widget.ProgressBar(this@DownloadsActivity, null,
                            android.R.attr.progressBarStyleHorizontal).apply {
                            max = 100
                            if (r.percent >= 0) { isIndeterminate = false; progress = r.percent }
                            else isIndeterminate = true
                        }, LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
                        col.addView(TextView(this@DownloadsActivity).apply {
                            text = (if (r.percent >= 0) "${r.percent}% • " else "") + r.text
                            textSize = 12f
                        })
                    } else {
                        col.addView(TextView(this@DownloadsActivity).apply {
                            text = "❌ " + r.text + "\nTap to remove"
                            textSize = 12f
                            setTextColor(Color.parseColor("#B00020"))
                        })
                    }
                    row.addView(img, LinearLayout.LayoutParams(px(110), px(62)))
                    row.addView(col, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                } else if (r is FileItem) {
                    val img = ImageView(this@DownloadsActivity).apply {
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        setBackgroundColor(Color.DKGRAY)
                    }
                    val key = r.uri.toString()
                    val bmp = thumbs[key]
                    if (bmp != null) img.setImageBitmap(bmp) else loadThumb(r)
                    val mb = r.size / 1048576.0
                    val tv = TextView(this@DownloadsActivity).apply {
                        text = r.name + "\n" + String.format("%.1f MB", mb)
                        textSize = 14f
                        maxLines = 3
                        setPadding(px(12), 0, 0, 0)
                    }
                    row.addView(img, LinearLayout.LayoutParams(px(110), px(62)))
                    row.addView(tv, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                }
                return row
            }
        }

        val lv = ListView(this)
        lv.adapter = adapter
        lv.setOnItemClickListener { _, _, i, _ ->
            val r = rows[i]
            if (r is FileItem) {
                play(r)
            } else if (r is Dl && r.state == 2) {
                Store.downloads.remove(r)
                rebuild()
            }
        }
        lv.setOnItemLongClickListener { _, _, i, _ ->
            val r = rows[i]
            if (r is FileItem) confirmDelete(r)
            true
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar)
            addView(hint)
            addView(empty)
            addView(lv, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        }
        setContentView(root)
    }

    override fun onResume() {
        super.onResume()
        lastRunning = -1
        h.post(tick)
    }

    override fun onPause() {
        super.onPause()
        h.removeCallbacks(tick)
    }

    private fun loadFiles() {
        val list = ArrayList<FileItem>()
        val proj = arrayOf(
            MediaStore.Downloads._ID,
            MediaStore.Downloads.DISPLAY_NAME,
            MediaStore.Downloads.SIZE,
            MediaStore.Downloads.MIME_TYPE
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
                            c.getString(3) ?: "video/*"
                        )
                    )
                }
            }
        } catch (e: Exception) {
        }
        files = list
    }

    private fun rebuild() {
        val r = ArrayList<Any>()
        r.addAll(Store.downloads.filter { it.state != 1 }.reversed())
        r.addAll(files)
        rows = r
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
        val i = Intent(Intent.ACTION_VIEW)
            .setDataAndType(f.uri, f.mime)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            startActivity(i)
        } catch (e: Exception) {
            Toast.makeText(this, "No video player found", Toast.LENGTH_LONG).show()
        }
    }

    private fun confirmDelete(f: FileItem) {
        AlertDialog.Builder(this)
            .setTitle("Delete this video?")
            .setMessage(f.name)
            .setPositiveButton("Delete") { _, _ ->
                try {
                    contentResolver.delete(f.uri, null, null)
                } catch (e: Exception) {
                    Toast.makeText(this, "Could not delete", Toast.LENGTH_LONG).show()
                }
                loadFiles()
                rebuild()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }
}
