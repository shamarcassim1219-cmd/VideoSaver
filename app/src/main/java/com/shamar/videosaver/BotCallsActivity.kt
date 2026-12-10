package com.shamar.videosaver

import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

/** Settings → Bots → WhatsApp Bot → Calls: calls your own WhatsApp received (the bot sees them as a linked device). */
class BotCallsActivity : DarkUi() {
    private val cOrange = Color.parseColor("#FF9F0A")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Calls")
        load()
    }

    private fun load() {
        content.removeAllViews()
        content.addView(tv("Loading…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r = try { Bot.calls(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    !r.ok -> message(r.message("Could not load the calls."))
                    else -> show(r.json.optJSONArray("calls") ?: JSONArray())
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
        val missed = (0 until list.length()).count { list.optJSONObject(it)?.optString("state") == "missed" }
        content.addView(tv("Shows calls that came in while your bot was linked. Pull back in to refresh.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())
        content.addView(section("${list.length()} calls" + if (missed > 0) " • $missed missed" else ""))
        if (list.length() == 0) {
            content.addView(card().apply { addView(tv("No calls yet.", 15f, cSub).apply { gravity = Gravity.CENTER }) }, lp())
            return
        }
        content.addView(card(0).apply {
            for (i in 0 until list.length()) {
                val c = list.optJSONObject(i) ?: continue
                if (i > 0) addView(View(this@BotCallsActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(70) })
                addView(row(c))
            }
        }, lp())
        content.addView(btn("Refresh", 1) { load() }, lp(14))
    }

    private fun row(c: JSONObject): View {
        val name = c.optString("name").ifEmpty { "Unknown" }
        val jid = c.optString("jid")
        val state = c.optString("state")
        val secs = c.optInt("secs")
        val (label, color) = when (state) {
            "missed" -> "Missed" to cRed
            "answered" -> ("Answered" + if (secs > 0) "  •  %d:%02d".format(secs / 60, secs % 60) else "") to cWa
            "rejected" -> "Rejected" to cOrange
            else -> "Ringing" to cSub
        }
        val kind = (if (c.optBoolean("group")) "Group " else "") + (if (c.optBoolean("video")) "video call" else "voice call")
        val pic = c.optString("pic")
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(12), px(14), px(12))
            if (jid.endsWith("@s.whatsapp.net")) setOnClickListener {
                startActivity(Intent(this@BotCallsActivity, ContactProfileActivity::class.java).putExtra("jid", jid).putExtra("name", name).putExtra("pic", pic))
            }
            addView(FrameLayout(this@BotCallsActivity).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#3A3A3C")) }
                clipToOutline = true
                outlineProvider = ViewOutlineProvider.BACKGROUND
                addView(TextView(this@BotCallsActivity).apply {
                    text = name.firstOrNull { it.isLetter() }?.uppercase() ?: "👤"
                    setTextColor(Color.WHITE); textSize = 17f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
                }, FrameLayout.LayoutParams(-1, -1))
                if (pic.isNotEmpty()) addView(ImageView(this@BotCallsActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    Avatars.load(pic, this)
                }, FrameLayout.LayoutParams(-1, -1))
            }, LinearLayout.LayoutParams(px(44), px(44)))
            addView(LinearLayout(this@BotCallsActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, px(8), 0)
                addView(tv(name, 15f, if (state == "missed") cRed else cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
                addView(tv("$label  •  $kind", 12f, color).apply { setPadding(0, px(2), 0, 0) })
                addView(tv(fmtTime(c.optLong("at")), 12f, cSub).apply { setPadding(0, px(1), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            if (jid.endsWith("@s.whatsapp.net")) {
                addView(tv("Call", 13f, cWa, true).apply {
                    background = shape(cCard2, 12)
                    setPadding(px(14), px(8), px(14), px(8))
                    setOnClickListener {
                        try { startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:+" + jid.substringBefore("@").substringBefore(":")))) } catch (e: Exception) { toast("Can't open the dialer") }
                    }
                })
            }
        }
    }
}
