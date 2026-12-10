package com.shamar.videosaver

import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import kotlin.concurrent.thread

/** Settings → Bots → WhatsApp Bot → Blocked contacts: the people blocked on your own WhatsApp, with Unblock. */
class BlockedActivity : DarkUi() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Blocked contacts")
        load(null)
    }

    private fun load(unblockJid: String?) {
        content.removeAllViews()
        content.addView(tv(if (unblockJid == null) "Loading…" else "Unblocking…", 14f, cSub).apply {
            gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0)
        }, lp())
        thread {
            val r = try { if (unblockJid != null) Bot.unblock(this, unblockJid) else Bot.blocked(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message("No connection. Please try again.")
                    !r.ok -> message(r.message("Could not load the blocked list."))
                    else -> {
                        if (unblockJid != null) toast("Unblocked ✅")
                        show(r.json.optJSONArray("blocked") ?: JSONArray())
                    }
                }
            }
        }
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { load(null) }, lp(10))
    }

    private fun show(list: JSONArray) {
        content.removeAllViews()
        content.addView(tv("Blocked contacts can't call you or send you messages.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())
        content.addView(section("${list.length()} blocked"))
        if (list.length() == 0) {
            content.addView(card().apply {
                addView(tv("You haven't blocked anyone.", 15f, cSub).apply { gravity = Gravity.CENTER })
            }, lp())
            return
        }
        content.addView(card(0).apply {
            for (i in 0 until list.length()) {
                val b = list.optJSONObject(i) ?: continue
                if (i > 0) addView(View(this@BlockedActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(70) })
                addView(row(b.optString("jid"), b.optString("name"), b.optString("pic"), b.optLong("since", 0L), i < 60))
            }
        }, lp())
    }

    private fun row(jid: String, name: String, pic: String, since: Long = 0L, loadPhoto: Boolean = true) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(px(14), px(12), px(12), px(12))
        addView(FrameLayout(this@BlockedActivity).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#3A3A3C")) }
            clipToOutline = true
            outlineProvider = ViewOutlineProvider.BACKGROUND
            addView(TextView(this@BlockedActivity).apply {
                text = name.firstOrNull { it.isLetter() }?.uppercase() ?: "👤"
                setTextColor(Color.WHITE); textSize = 17f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
            }, FrameLayout.LayoutParams(-1, -1))
            if (loadPhoto && jid.endsWith("@s.whatsapp.net")) addView(ImageView(this@BlockedActivity).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                Avatars.loadContact(this@BlockedActivity, jid, this)
            }, FrameLayout.LayoutParams(-1, -1))
        }, LinearLayout.LayoutParams(px(44), px(44)))
        addView(LinearLayout(this@BlockedActivity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, px(8), 0)
            addView(tv(name, 15f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
            val n = jid.substringBefore("@").substringBefore(":")
            if (jid.endsWith("@s.whatsapp.net") && !name.contains(n)) addView(tv("+$n", 12f, cSub))
            if (since > 0L) addView(tv("Seen blocked since " + java.text.SimpleDateFormat("d MMM yyyy, h:mm a", java.util.Locale.getDefault()).format(java.util.Date(since)), 11f, cSub))
        }, LinearLayout.LayoutParams(0, -2, 1f))
        addView(tv("Unblock", 13f, cWa, true).apply {
            background = shape(cCard2, 12)
            setPadding(px(12), px(8), px(12), px(8))
            setOnClickListener {
                AlertDialog.Builder(this@BlockedActivity)
                    .setMessage("Unblock $name?")
                    .setPositiveButton("Unblock") { _, _ -> load(jid) }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
        })
    }
}
