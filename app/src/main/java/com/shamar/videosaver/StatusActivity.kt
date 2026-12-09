package com.shamar.videosaver

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import kotlin.concurrent.thread

/**
 * WhatsApp status saver. WhatsApp keeps the statuses you have viewed in a hidden folder; the person allows this app to read
 * that one folder once (system folder picker), then the statuses show as a grid and can be saved to Downloads/VideoSaver/Status.
 */
class StatusActivity : AppCompatActivity() {
    private class Item(val uri: Uri, val name: String, val mime: String, val modified: Long)

    // same look as the Vidro home screen: cream page, white cards, green accent
    private val cBg = Color.parseColor("#F4F1EA")
    private val cCard = Color.parseColor("#FFFFFF")
    private val cText = Color.parseColor("#16231E")
    private val cSub = Color.parseColor("#6B756F")
    private val cGreen = Color.parseColor("#0F9D6E")
    private val cChip = Color.parseColor("#EDE9DF")

    private lateinit var content: LinearLayout
    private lateinit var scroll: ScrollView
    private var source = "wa"            // "wa" = WhatsApp, "biz" = WhatsApp Business
    private var items: List<Item> = emptyList()
    private val thumbs = HashMap<String, Bitmap?>()

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun prefs() = getSharedPreferences("vidro", Context.MODE_PRIVATE)
    private fun key() = "status_tree_$source"

    private fun shape(fill: Int, r: Int) = GradientDrawable().apply {
        setColor(fill); cornerRadius = px(r).toFloat()
    }

    private fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    private fun btn(t: String, primary: Boolean, onClick: () -> Unit) = tv(t, 15f, if (primary) Color.WHITE else cText, true).apply {
        gravity = Gravity.CENTER
        background = shape(if (primary) cGreen else cChip, 16)
        setPadding(px(14), px(14), px(14), px(14))
        setOnClickListener { onClick() }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        androidx.core.view.WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true
        }
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(14), px(8), px(14), px(20)) }
        scroll = ScrollView(this).apply { addView(content, FrameLayout.LayoutParams(-1, -2)) }
        val back = tv("‹", 30f, cText, true).apply {
            setPadding(px(8), 0, px(14), px(4)); setOnClickListener { finish() }
        }
        val title = tv("Status saver", 20f, cText, true)
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(12), px(14), px(8))
            addView(back); addView(title, LinearLayout.LayoutParams(0, -2, 1f))
            addView(tv("Refresh", 14f, cGreen, true).apply { setPadding(px(10), px(8), px(10), px(8)); setOnClickListener { load() } })
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(top, LinearLayout.LayoutParams(-1, -2))
            addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        }
        setContentView(root)
        load()
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
        License.watch(this)
    }

    override fun onPause() {
        License.unwatch()
        super.onPause()
    }

    private fun statusFolderHint(): Uri {
        val pkg = if (source == "biz") "com.whatsapp.w4b" else "com.whatsapp"
        val folder = if (source == "biz") "WhatsApp Business" else "WhatsApp"
        val id = "primary:Android/media/$pkg/$folder/Media/.Statuses"
        return DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", id)
    }

    @Suppress("DEPRECATION")
    private fun askAccess() {
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        i.putExtra(DocumentsContract.EXTRA_INITIAL_URI, statusFolderHint())
        startActivityForResult(i, 77)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 77) return
        val u = data?.data
        if (resultCode != Activity.RESULT_OK || u == null) return
        try {
            contentResolver.takePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (e: Exception) { }
        prefs().edit().putString(key(), u.toString()).apply()
        load()
    }

    private fun header(): View = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        val a = tv("WhatsApp", 14f, if (source == "wa") Color.WHITE else cSub, true).apply {
            gravity = Gravity.CENTER
            background = shape(if (source == "wa") cGreen else cCard, 12)
            setPadding(px(10), px(10), px(10), px(10))
            setOnClickListener { source = "wa"; load() }
        }
        val b = tv("WhatsApp Business", 14f, if (source == "biz") Color.WHITE else cSub, true).apply {
            gravity = Gravity.CENTER
            background = shape(if (source == "biz") cGreen else cCard, 12)
            setPadding(px(10), px(10), px(10), px(10))
            setOnClickListener { source = "biz"; load() }
        }
        addView(a, LinearLayout.LayoutParams(0, -2, 1f).apply { rightMargin = px(6) })
        addView(b, LinearLayout.LayoutParams(0, -2, 1f))
    }

    private fun load() {
        content.removeAllViews()
        content.addView(header(), LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(12) })
        val tree = prefs().getString(key(), null)
        if (tree == null) {
            content.addView(tv("Allow access to your statuses", 18f, cText, true))
            content.addView(tv(
                "First open the status in " + (if (source == "biz") "WhatsApp Business" else "WhatsApp") +
                    " so it is saved on the phone. Then tap the button, and in the screen that opens tap \"Use this folder\" and \"Allow\". " +
                    "You do this only once.", 14f, cSub).apply { setPadding(0, px(8), 0, px(16)) })
            content.addView(btn("Allow access", true) { askAccess() }, LinearLayout.LayoutParams(-1, -2))
            return
        }
        content.addView(tv("Loading...", 14f, cSub))
        thread {
            val list = try { listStatuses(Uri.parse(tree)) } catch (e: Exception) { null }
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                content.removeAllViews()
                content.addView(header(), LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(12) })
                if (list == null) {
                    // access was removed or the folder moved
                    prefs().edit().remove(key()).apply()
                    content.addView(tv("Could not read the folder. Allow access again.", 14f, cSub).apply { setPadding(0, 0, 0, px(12)) })
                    content.addView(btn("Allow access", true) { askAccess() }, LinearLayout.LayoutParams(-1, -2))
                } else if (list.isEmpty()) {
                    content.addView(tv("No statuses found. Open a status in WhatsApp first, then tap Refresh.", 14f, cSub))
                } else {
                    items = list
                    content.addView(btn("Save all (${list.size})", true) { saveAll() }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(12) })
                    showGrid(list)
                }
            }
        }
    }

    private fun listStatuses(tree: Uri): List<Item> {
        val root = DocumentsContract.getTreeDocumentId(tree)
        val kids = DocumentsContract.buildChildDocumentsUriUsingTree(tree, root)
        val out = ArrayList<Item>()
        contentResolver.query(kids, arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_LAST_MODIFIED
        ), null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val mime = c.getString(2) ?: continue
                if (!(mime.startsWith("image/") || mime.startsWith("video/"))) continue
                out.add(Item(DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)), c.getString(1) ?: "status", mime, c.getLong(3)))
            }
        } ?: throw Exception("no access")
        return out.sortedByDescending { it.modified }
    }

    private fun showGrid(list: List<Item>) {
        val cols = 3
        val w = (resources.displayMetrics.widthPixels - px(28) - px(8) * (cols - 1)) / cols
        var row: LinearLayout? = null
        list.forEachIndexed { idx, item ->
            if (idx % cols == 0) {
                row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
                content.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            }
            val iv = ImageView(this).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = shape(cCard, 12)
                clipToOutline = true
                setOnClickListener { actions(item) }
            }
            val tile = FrameLayout(this).apply {
                addView(iv, FrameLayout.LayoutParams(w, (w * 1.4f).toInt()))
                if (item.mime.startsWith("video/")) addView(tv("▶", 20f, Color.WHITE, true),
                    FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
            }
            row!!.addView(tile, LinearLayout.LayoutParams(w, -2).apply { rightMargin = if (idx % cols < cols - 1) px(8) else 0 })
            loadThumb(item, iv, w)
        }
    }

    private fun loadThumb(it: Item, iv: ImageView, w: Int) {
        val k = it.uri.toString()
        if (thumbs.containsKey(k)) { iv.setImageBitmap(thumbs[k]); return }
        thread {
            var bmp: Bitmap? = null
            try {
                if (it.mime.startsWith("video/")) {
                    val r = MediaMetadataRetriever()
                    try { r.setDataSource(this, it.uri); bmp = r.getFrameAtTime(0) } finally { try { r.release() } catch (e: Exception) { } }
                } else {
                    val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    contentResolver.openInputStream(it.uri)?.use { s -> BitmapFactory.decodeStream(s, null, o) }
                    var ss = 1
                    while (o.outWidth / ss > w * 2) ss *= 2
                    val o2 = BitmapFactory.Options().apply { inSampleSize = ss }
                    bmp = contentResolver.openInputStream(it.uri)?.use { s -> BitmapFactory.decodeStream(s, null, o2) }
                }
            } catch (e: Throwable) { }   // Throwable: a huge picture must not stop the whole app (OutOfMemoryError)
            runOnUiThread { thumbs[k] = bmp; iv.setImageBitmap(bmp) }
        }
    }

    private fun actions(it: Item) {
        val d = android.app.Dialog(this)
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(cCard, 22)
            setPadding(px(18), px(18), px(18), px(18))
            addView(tv(if (it.mime.startsWith("video/")) "Video status" else "Photo status", 17f, cText, true).apply { setPadding(0, 0, 0, px(12)) })
            addView(btn("Preview", false) { d.dismiss(); preview(it) }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            addView(btn("Save", true) { d.dismiss(); thread { val ok = save(it); runOnUiThread { toast(if (ok) "Saved to Downloads/VideoSaver/Status" else "Could not save") } } },
                LinearLayout.LayoutParams(-1, -2))
        }
        d.setContentView(col)
        d.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        d.window?.setLayout((resources.displayMetrics.widthPixels * 0.85f).toInt(), ViewGroup.LayoutParams.WRAP_CONTENT)
        d.show()
    }

    private fun preview(it: Item) {
        if (it.mime.startsWith("video/")) {
            startActivity(Intent(this, PlayerActivity::class.java)
                .putExtra("uri", it.uri.toString()).putExtra("name", it.name).putExtra("mime", it.mime))
        } else {
            startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(it.uri, it.mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        }
    }

    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_SHORT).show()

    private fun save(it: Item): Boolean = try {
        val v = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, it.name)
            put(MediaStore.Downloads.MIME_TYPE, it.mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver/Status")
        }
        val dst = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: throw Exception("insert")
        try { contentResolver.openInputStream(it.uri)!!.use { i -> contentResolver.openOutputStream(dst)!!.use { o -> i.copyTo(o) } } }
        catch (e: Exception) { try { contentResolver.delete(dst, null, null) } catch (x: Exception) { }; throw e }
        true
    } catch (e: Exception) { false }

    private fun saveAll() {
        val list = items
        toast("Saving ${list.size}...")
        thread {
            var n = 0
            for (x in list) if (save(x)) n++
            runOnUiThread { toast("Saved $n of ${list.size}") }
        }
    }
}
