package com.shamar.videosaver

import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Bundle
import android.provider.MediaStore
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

/**
 * Tap a contact's picture in a chat or in the call list: the full size profile photo (save it to the gallery),
 * about text, last seen / online (only what WhatsApp lets your account see), the calls with this person and
 * the messages this person deleted.
 */
class ContactProfileActivity : DarkUi() {
    private lateinit var jid: String
    private var name = ""
    private var photo: ByteArray? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        jid = intent.getStringExtra("jid") ?: ""
        name = intent.getStringExtra("name") ?: ""
        if (jid.isEmpty()) { finish(); return }
        setupScreen(name.ifEmpty { "Contact" })
        build()
    }

    private fun number() = "+" + jid.substringBefore("@").substringBefore(":")

    private fun build() {
        content.removeAllViews()
        val img = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = shape(cCard, 20)
            clipToOutline = true
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
        }
        val holder = android.widget.FrameLayout(this).apply {
            addView(img, android.widget.FrameLayout.LayoutParams(-1, -1))
        }
        content.addView(holder, lp(8, -1, px(300)))
        val who = tv(name.ifEmpty { number() }, 20f, cText, true).apply { setPadding(px(4), px(14), px(4), 0) }
        content.addView(who, lp())
        if (jid.endsWith("@s.whatsapp.net")) content.addView(tv(number(), 14f, cSub).apply { setPadding(px(4), px(2), px(4), 0) }, lp())

        val seen = tv("Checking…", 15f, cText)
        content.addView(section("Last seen"))
        content.addView(card().apply { addView(seen) }, lp())

        val about = tv("", 15f, cText)
        val aboutCard = card().apply { addView(about) }
        aboutCard.visibility = View.GONE
        content.addView(aboutCard, lp(10))

        val save = btn("Save photo to gallery", 0) { b ->
            val bytes = photo
            if (bytes == null) { toast("No photo to save"); return@btn }
            b.isEnabled = false
            thread {
                val ok = try { savePhoto(bytes); true } catch (e: Exception) { false }
                runOnUiThread { b.isEnabled = true; toast(if (ok) "Saved to Pictures/Vidro" else "Could not save the photo") }
            }
        }
        save.visibility = View.GONE
        content.addView(save, lp(14))

        val callsBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val delBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        content.addView(section("Calls with this contact"))
        content.addView(callsBox, lp())
        content.addView(section("Deleted messages"))
        content.addView(delBox, lp())
        callsBox.addView(card().apply { addView(tv("Loading…", 14f, cSub)) })
        delBox.addView(card().apply { addView(tv("Loading…", 14f, cSub)) })

        // the small picture from the chat list shows at once while the full size one loads
        val smallPic = intent.getStringExtra("pic") ?: ""
        if (smallPic.isNotEmpty()) Avatars.load(smallPic, img)

        thread {
            val r = try { Bot.profile(this, jid) } catch (e: Exception) { null }
            var bmp: Bitmap? = null
            var bytes: ByteArray? = null
            val pic = r?.json?.optString("pic").orEmpty()
            if (r != null && r.ok && pic.isNotEmpty()) {
                try {
                    val conn = java.net.URL(pic).openConnection() as java.net.HttpURLConnection
                    conn.connectTimeout = 10_000; conn.readTimeout = 20_000
                    bytes = conn.inputStream.use { it.readBytes() }
                    conn.disconnect()
                    val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
                    var sample = 1
                    while (o.outWidth / (sample * 2) >= 1400) sample *= 2
                    bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
                } catch (e: Exception) { }
            }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> seen.text = if (Err.online(this)) Err.SERVER else Err.NO_NET
                    !r.ok -> seen.text = r.message("Could not load this profile.")
                    else -> {
                        seen.text = seenText(r.json)
                        val a = r.json.optString("about")
                        if (a.isNotEmpty()) { about.text = "About\n" + a; aboutCard.visibility = View.VISIBLE }
                        val n = r.json.optString("name")
                        if (name.isEmpty() && n.isNotEmpty()) who.text = n
                    }
                }
                if (bmp != null && bytes != null) { img.setImageBitmap(bmp); photo = bytes; save.visibility = View.VISIBLE }
                else if (smallPic.isEmpty()) {
                    holder.addView(tv("No profile photo\n(or it is hidden from you)", 14f, cSub).apply { gravity = Gravity.CENTER }, android.widget.FrameLayout.LayoutParams(-1, -1))
                }
            }
        }

        thread {
            val calls = try { Bot.calls(this) } catch (e: Exception) { null }
            val del = try { Bot.deleted(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                fillCalls(callsBox, calls?.takeIf { it.ok }?.json?.optJSONArray("calls"))
                fillDeleted(delBox, del?.takeIf { it.ok }?.json?.optJSONArray("deleted"))
            }
        }
    }

    private fun seenText(j: JSONObject): String {
        val p = j.optString("presence")
        val ls = j.optLong("lastSeen", 0L)
        return when {
            p == "available" -> "🟢  Online now"
            p == "composing" -> "🟢  Online, typing…"
            p == "recording" -> "🟢  Online, recording audio…"
            ls > 0 -> "Last seen " + fmtTime(ls)
            p == "unavailable" -> "Offline (the time is hidden by this person)"
            else -> "Hidden. This person's privacy settings do not show last seen / online to you."
        }
    }

    private fun savePhoto(bytes: ByteArray) {
        val v = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "WA_" + jid.substringBefore("@").substringBefore(":") + "_" + System.currentTimeMillis() + ".jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Vidro")
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v) ?: throw Exception("no uri")
        contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: throw Exception("no stream")
    }

    private fun fillCalls(box: LinearLayout, all: JSONArray?) {
        box.removeAllViews()
        val mine = ArrayList<JSONObject>()
        if (all != null) for (i in 0 until all.length()) all.optJSONObject(i)?.let { if (it.optString("jid") == jid) mine.add(it) }
        if (all == null) { box.addView(card().apply { addView(tv("Could not load the calls.", 14f, cSub)) }); return }
        if (mine.isEmpty()) { box.addView(card().apply { addView(tv("No calls with this contact.", 14f, cSub)) }); return }
        box.addView(card().apply {
            for (c in mine) {
                val state = c.optString("state")
                val secs = c.optInt("secs")
                val label = when (state) {
                    "missed" -> "Missed"; "answered" -> "Answered" + if (secs > 0) "  •  %d:%02d".format(secs / 60, secs % 60) else ""
                    "rejected" -> "Rejected"; else -> "Ringing"
                }
                val kind = if (c.optBoolean("video")) "video call" else "voice call"
                addView(tv("$label  •  $kind", 14f, if (state == "missed") cRed else cText, true).apply { setPadding(0, px(6), 0, 0) })
                addView(tv(fmtTime(c.optLong("at")), 12f, cSub))
            }
        })
    }

    private fun fillDeleted(box: LinearLayout, all: JSONArray?) {
        box.removeAllViews()
        if (all == null) { box.addView(card().apply { addView(tv("Could not load the deleted messages.", 14f, cSub)) }); return }
        val mine = ArrayList<JSONObject>()
        for (i in 0 until all.length()) all.optJSONObject(i)?.let { if (it.optString("who") == jid || it.optString("jid") == jid) mine.add(it) }
        if (mine.isEmpty()) {
            box.addView(card().apply { addView(tv("Nothing deleted by this contact since Anti delete was turned on.", 14f, cSub)) })
            return
        }
        box.addView(card().apply {
            for (e in mine) {
                val kind = e.optString("kind")
                val text = e.optString("text").ifEmpty { "(a $kind)" }
                addView(tv(text, 15f, cText).apply { setPadding(0, px(8), 0, 0) })
                addView(tv("Deleted " + fmtTime(e.optLong("at")), 12f, cSub))
            }
        })
    }
}
