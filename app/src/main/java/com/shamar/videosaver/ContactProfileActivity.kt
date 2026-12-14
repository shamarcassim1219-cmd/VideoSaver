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
        // Use an already-known avatar as an immediate fallback while the server refreshes
        // the full-size image. This is display-only; nothing is saved to the phone gallery.
        val smallPic = intent.getStringExtra("pic") ?: ""
        if (smallPic.isNotBlank()) Avatars.load(smallPic, img)
        val who = tv(name.ifEmpty { number() }, 20f, cText, true).apply { setPadding(px(4), px(14), px(4), 0) }
        content.addView(who, lp())
        if (jid.endsWith("@s.whatsapp.net")) content.addView(tv(number(), 14f, cSub).apply { setPadding(px(4), px(2), px(4), 0) }, lp())

        val seen = tv("Checking…", 15f, cText)
        content.addView(section("Last seen"))
        content.addView(card().apply { addView(seen) }, lp())
        content.addView(btn("Refresh profile and photo", 0) { build() }, lp(8))
        val presenceHistoryBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        content.addView(section("Online / offline history"))
        presenceHistoryBox.addView(card().apply { addView(tv("Loading history…", 13f, cSub)) })
        content.addView(presenceHistoryBox, lp())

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

        // Load the full-size photo through the authenticated server proxy. Nothing is saved to gallery.
        thread {
            val r: Bot.Resp? = try { Bot.loadContactProfile(this, jid) } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> seen.text = if (Err.online(this)) "Profile details are temporarily unavailable. Try again." else Err.NO_NET
                    !r.ok -> seen.text = r.message("Profile details are temporarily unavailable. Try again.")
                    else -> {
                        seen.text = seenText(r.json)
                        if (!r.json.optBoolean("trackOnline", true)) seen.setOnClickListener { startActivity(android.content.Intent(this, LastSeenActivity::class.java)) }
                        fillPresenceHistory(presenceHistoryBox, r.json)
                        val a = r.json.optString("about").trim()
                        if (a.isNotEmpty() && a != "[object Object]") { about.text = "About\n" + a; aboutCard.visibility = View.VISIBLE }
                        val n = r.json.optString("name")
                        if (name.isEmpty() && n.isNotEmpty()) who.text = n
                    }
                }
            }
        }

        // Fetch bytes only to prepare the explicit Save button. Nothing is written to the gallery here.
        thread {
            val bytes = try { Bot.profilePhoto(this, jid) } catch (_: Exception) { null }
            val bmp = if (bytes != null) try {
                val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
                var sample = 1
                while (o.outWidth / (sample * 2) >= 1400) sample *= 2
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
            } catch (_: Exception) { null } else null
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (bytes != null && bmp != null) { img.tag = "profile:$jid"; img.setImageBitmap(bmp); photo = bytes; save.visibility = View.VISIBLE }
                else if (img.drawable == null && smallPic.isEmpty()) holder.addView(tv("Profile photo is unavailable or hidden. Update the bot server and retry.", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(18), px(12), px(18), px(12)) }, android.widget.FrameLayout.LayoutParams(-1, -1))
            }
        }

        thread {
            val calls = try { Bot.calls(this) } catch (e: Exception) { null }
            val del: Bot.Resp? = try { Bot.loadDeletedMessages(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                fillCalls(callsBox, calls?.takeIf { it.ok }?.json?.optJSONArray("calls"))
                if (del == null) {
                    fillDeletedError(delBox, if (Err.online(this)) Err.SERVER else Err.NO_NET)
                } else if (!del.ok) {
                    fillDeletedError(delBox, del.message("Could not load deleted messages. HTTP ${del.code}"))
                } else {
                    val deleted = del.json.optJSONArray("deleted")
                    if (deleted == null) fillDeletedError(delBox, "The bot server returned an incomplete deleted-messages response. Update and restart the bot server.")
                    else fillDeleted(delBox, deleted)
                }
            }
        }
    }

    private fun seenText(j: JSONObject): String {
        // Nothing is shown unless it really came from WhatsApp while "Track online / offline" was on.
        if (!j.optBoolean("trackOnline", true)) return "Last seen is off. Turn on \"Track online / offline\" in Last Seen (tap here) to see it."
        val p = j.optString("presence")
        val ls = j.optLong("lastSeen", 0L)
        val oldState = j.optString("lastPresence")
        val oldAt = j.optLong("lastPresenceAt")
        return when {
            p == "available" -> "Online now"
            p == "composing" -> "Online, typing…"
            p == "recording" -> "Online, recording audio…"
            ls > 0 -> "Last seen " + fmtTime(ls)
            p == "unavailable" -> "Offline now (exact last-seen time was not shared)"
            j.optBoolean("hidden") -> "Hidden. This contact's privacy settings do not share last seen or online with your account."
            oldState == "offline" && oldAt > 0 -> "Last seen " + fmtTime(oldAt) + " (last detected offline)"
            oldState == "online" && oldAt > 0 -> "Last detected online " + fmtTime(oldAt) + " (current status unavailable)"
            else -> "Hidden. This contact's privacy settings do not share last seen or online with your account."
        }
    }

    private fun fillPresenceHistory(box: LinearLayout, profile: JSONObject) {
        box.removeAllViews()
        if (!profile.optBoolean("trackOnline", true)) {
            box.addView(card().apply { addView(tv("History is off while \"Track online / offline\" is off.", 13f, cSub)) })
            return
        }
        val events = profile.optJSONArray("presenceHistory") ?: JSONArray()
        if (events.length() == 0) {
            box.addView(card().apply {
                addView(tv(if (profile.optBoolean("hidden")) "Nothing to show. This contact hides last seen and online from your account." else "No presence history received yet. It appears when WhatsApp shares online/offline updates with the linked account.", 13f, cSub))
            })
            return
        }
        box.addView(card().apply {
            for (i in 0 until events.length()) {
                val e = events.optJSONObject(i) ?: continue
                val online = e.optString("state") == "online"
                val first = e.optBoolean("initial")
                addView(tv(if (first) (if (online) "Detected online (first seen)" else "Detected offline (first seen)") else if (online) "Came online" else "Went offline", 14f, if (online) cWa else cText, true).apply {
                    setPadding(0, px(7), 0, px(2))
                })
                addView(tv(fmtTime(e.optLong("at")), 12f, cSub))
                if (i < events.length() - 1) addView(View(this@ContactProfileActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, px(1)).apply { topMargin = px(7) })
            }
        })
    }

    private fun savePhoto(bytes: ByteArray) {
        val v = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "WA_" + jid.substringBefore("@").substringBefore(":") + "_" + System.currentTimeMillis() + ".jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Vidro")
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v) ?: throw Exception("no uri")
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: throw Exception("bad image")
        contentResolver.openOutputStream(uri)?.use { stream ->
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 94, stream)) throw Exception("encode failed")
        } ?: throw Exception("no stream")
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

    private fun fillDeletedError(box: LinearLayout, error: String) {
        box.removeAllViews()
        box.addView(card().apply { addView(tv(error, 13f, cSub)) }, lp())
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
