package com.shamar.videosaver

import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.concurrent.thread

/** Settings -> Bots -> WhatsApp Bot -> View once: view-once photos, videos and voices the bot kept when they arrived. */
class ViewOnceActivity : DarkUi() {
    private val h = Handler(Looper.getMainLooper())
    private val mediaDir by lazy { File(cacheDir, "botmedia").apply { mkdirs() } }
    private val pool = java.util.concurrent.Executors.newFixedThreadPool(2)
    private var audio: android.media.MediaPlayer? = null
    private var playingBtn: TextView? = null
    private var playingLabel = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("View once")
        load()
    }

    private fun load() {
        content.removeAllViews()
        content.addView(tv("Loading...", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r = try { Bot.viewOnce(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    !r.ok -> message(r.message("Could not load the view once items."))
                    else -> show(r.json.optJSONArray("items") ?: JSONArray())
                }
            }
        }
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { load() }, lp(10))
    }

    private fun show(list: JSONArray) {
        content.removeAllViews()
        content.addView(tv("View once photos, videos and voices that reached your bot. They are downloaded the moment they arrive and kept on your own server.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())
        if (list.length() == 0) {
            content.addView(section("0 items"))
            content.addView(card().apply {
                addView(tv("Nothing yet. A view once message that arrives while your bot is connected will show up here.", 15f, cSub).apply { gravity = Gravity.CENTER })
            }, lp())
            content.addView(btn("Refresh", 1) { load() }, lp(14))
            return
        }
        content.addView(section("${list.length()} items"))
        for (i in 0 until list.length()) {
            val it = list.optJSONObject(i) ?: continue
            content.addView(item(it), lp(10))
        }
        content.addView(btn("Refresh", 1) { load() }, lp(14))
    }

    private fun item(o: JSONObject): View {
        val id = o.optString("id")
        val kind = o.optString("kind")
        val name = o.optString("name").ifEmpty { "Unknown" }
        val who = o.optString("who")
        val sub = (if (o.optBoolean("fromMe")) "You sent  -  " else "") + (if (who.isNotEmpty()) "$who  -  " else "") + fmtTime(o.optLong("at"))
        return card(14).apply {
            addView(tv(name, 15f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
            addView(tv(sub, 12f, cSub), lp(2))
            when (kind) {
                "video" -> addView(openButton("Play video", id, "mp4", "video/mp4"), lp(10))
                "audio" -> addView(openButton("Play voice", id, "ogg", "audio/ogg"), lp(10))
                else -> addView(openButton("View photo", id, "jpg", "image/jpeg"), lp(10))
            }
            addView(LinearLayout(this@ViewOnceActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                val m = px(4)
                addView(btn("Save", 1) { withFile(o) { f -> savePublic(f, kind, id) } },
                    LinearLayout.LayoutParams(0, -2, 1f).apply { rightMargin = m })
                addView(btn("Share", 1) { withFile(o) { f -> shareFile(f, mimeOf(kind)) } },
                    LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = m; rightMargin = m })
                addView(btn("Delete", 2) { deleteItem(o) },
                    LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = m })
            }, lp(8))
        }
    }

    private fun extOf(kind: String) = when (kind) { "video" -> "mp4"; "audio" -> "ogg"; else -> "jpg" }
    private fun mimeOf(kind: String) = when (kind) { "video" -> "video/mp4"; "audio" -> "audio/ogg"; else -> "image/jpeg" }

    /** Downloads the item from the server (once) and hands over the local file. */
    private fun withFile(o: JSONObject, done: (File) -> Unit) {
        toast("Please wait...")
        fetch(o.optString("id"), extOf(o.optString("kind"))) { f ->
            if (f == null) toast("No longer available") else done(f)
        }
    }

    /** Saves a copy to the phone's gallery / music folder under a "Vidro" folder (no permission needed on Android 10+). */
    private fun savePublic(f: File, kind: String, id: String) {
        try {
            val collection = when (kind) {
                "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                else -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            val dir = when (kind) { "video" -> Environment.DIRECTORY_MOVIES; "audio" -> Environment.DIRECTORY_MUSIC; else -> Environment.DIRECTORY_PICTURES }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, "ViewOnce_" + id.takeLast(10) + "." + extOf(kind))
                put(MediaStore.MediaColumns.MIME_TYPE, mimeOf(kind))
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$dir/Vidro")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(collection, values) ?: throw Exception("no uri")
            contentResolver.openOutputStream(uri)?.use { out -> f.inputStream().use { it.copyTo(out) } }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            toast("Saved in $dir/Vidro")
        } catch (e: Exception) { toast("Could not save this") }
    }

    private fun shareFile(f: File, mime: String) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            startActivity(Intent.createChooser(
                Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), "Share"))
        } catch (e: Exception) { toast("Can't share this") }
    }

    /** Removes the item from the server (and the copy cached on this phone). */
    private fun deleteItem(o: JSONObject) {
        val id = o.optString("id")
        android.app.AlertDialog.Builder(this)
            .setTitle("Delete this item?")
            .setMessage("It is removed from your server. This cannot be undone.")
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Delete") { _, _ ->
                thread {
                    val r = try { Bot.viewOnceDelete(this, id) } catch (e: Exception) { null }
                    runOnUiThread {
                        if (!alive) return@runOnUiThread
                        if (r != null && r.ok) {
                            for (e in listOf("jpg", "mp4", "ogg")) File(mediaDir, "vo_" + id.filter { c -> c.isLetterOrDigit() } + "." + e).delete()
                            load()
                        } else toast("Could not delete")
                    }
                }
            }.show()
    }

    private fun fetch(id: String, ext: String, done: (File?) -> Unit) {
        val f = File(mediaDir, "vo_" + id.filter { it.isLetterOrDigit() } + "." + ext)
        if (f.exists() && f.length() > 0) { done(f); return }
        thread {
            val bytes = try { Bot.media(this, id) } catch (e: Exception) { null }
            if (bytes != null && bytes.isNotEmpty()) f.writeBytes(bytes)
            h.post { if (!isFinishing) done(if (f.exists() && f.length() > 0) f else null) }
        }
    }

    private fun openButton(t: String, id: String, ext: String, mime: String) = btn(t, 1) { b ->
        if (mime.startsWith("audio/") && playingBtn === b) { stopAudio(); b.text = t; return@btn }
        b.text = "Loading..."
        fetch(id, ext) { f ->
            b.text = t
            if (f == null) { toast("No longer available"); return@fetch }
            when {
                mime.startsWith("image/") -> showPhoto(f)
                mime.startsWith("video/") -> playVideo(f, mime)
                else -> playAudio(f, b, t)
            }
        }
    }

    private fun decode(f: File, max: Int): Bitmap? = try {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.absolutePath, o)
        var sample = 1
        while (maxOf(o.outWidth, o.outHeight) / (sample * 2) >= max) sample *= 2
        BitmapFactory.decodeFile(f.absolutePath, BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (e: Exception) { null }

    /** Full screen photo inside the app, tap to close. */
    private fun showPhoto(f: File) {
        val d = android.app.Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val iv = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER; setBackgroundColor(Color.BLACK)
            setOnClickListener { d.dismiss() }
        }
        d.setContentView(iv)
        d.show()
        pool.execute {
            val bmp = decode(f, 2000)
            h.post { if (bmp != null) iv.setImageBitmap(bmp) else { d.dismiss(); toast("Can't open this photo") } }
        }
    }

    private fun playVideo(f: File, mime: String) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            startActivity(Intent(this, PlayerActivity::class.java)
                .putExtra("uri", uri.toString()).putExtra("name", "View once video").putExtra("mime", mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        } catch (e: Exception) { toast("Can't play this video") }
    }

    private fun playAudio(f: File, b: TextView, label: String) {
        stopAudio()
        try {
            audio = android.media.MediaPlayer().apply {
                setDataSource(f.absolutePath)
                setOnCompletionListener { stopAudio() }
                prepare(); start()
            }
            playingBtn = b; playingLabel = label
            b.text = "Stop"
        } catch (e: Exception) { stopAudio(); toast("Can't play this voice") }
    }

    private fun stopAudio() {
        try { audio?.stop() } catch (_: Exception) {}
        try { audio?.release() } catch (_: Exception) {}
        audio = null
        playingBtn?.text = playingLabel
        playingBtn = null
    }

    override fun onPause() { stopAudio(); super.onPause() }
    override fun onDestroy() { stopAudio(); super.onDestroy() }
}
