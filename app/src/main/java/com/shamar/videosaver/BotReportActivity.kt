package com.shamar.videosaver

import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import org.json.JSONObject
import kotlin.concurrent.thread

/** Settings → Bots → WhatsApp Bot → Reports: a daily (last 24 hours) or weekly (last 7 days) summary of your chats and calls. */
class BotReportActivity : DarkUi() {
    private var period = "day"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Reports")
        load()
    }

    private fun load() {
        content.removeAllViews()
        content.addView(toggle(), lp())
        content.addView(tv("Loading…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        val p = period
        thread {
            val r = try { Bot.report(this, p) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive || p != period) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    !r.ok -> message(r.message("Could not load the report."))
                    else -> show(r.json.optJSONObject("report") ?: JSONObject())
                }
            }
        }
    }

    private fun toggle() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        addView(btn("Last 24 hours", if (period == "day") 0 else 1) { if (period != "day") { period = "day"; load() } }, LinearLayout.LayoutParams(0, -2, 1f))
        addView(btn("Last 7 days", if (period == "week") 0 else 1) { if (period != "week") { period = "week"; load() } },
            LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(10) })
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(toggle(), lp())
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { load() }, lp(10))
    }

    private fun stat(label: String, value: String, color: Int = cText) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        setPadding(0, px(6), 0, px(6))
        addView(tv(label, 14f, cSub), LinearLayout.LayoutParams(0, -2, 1f))
        addView(tv(value, 15f, color, true))
    }

    private fun secs(s: Int): String = when {
        s <= 0 -> "0s"
        s < 60 -> "${s}s"
        s < 3600 -> "${s / 60}m ${"%02d".format(s % 60)}s"
        else -> "${s / 3600}h ${"%02d".format(s % 3600 / 60)}m"
    }

    private fun who(o: JSONObject): String =
        o.optString("name").ifEmpty { "+" + o.optString("jid").substringBefore("@").substringBefore(":") }

    private fun hour(h: Int): String = "%d %s".format(if (h % 12 == 0) 12 else h % 12, if (h < 12) "AM" else "PM")

    private fun show(r: JSONObject) {
        content.removeAllViews()
        content.addView(toggle(), lp())
        val m = r.optJSONObject("msgs") ?: JSONObject()
        val c = r.optJSONObject("calls") ?: JSONObject()
        val week = r.optString("period") == "week"

        content.addView(section("Messages"))
        content.addView(card().apply {
            addView(stat("Received", m.optInt("received").toString()))
            addView(stat("Sent", m.optInt("sent").toString()))
            addView(stat("Chats with messages", m.optInt("chats").toString()))
            if (m.optInt("busyHour", -1) >= 0) addView(stat("Busiest hour", hour(m.optInt("busyHour"))))
            val k = m.optJSONObject("kinds")
            if (k != null) {
                val labels = mapOf("image" to "Photos", "video" to "Videos", "audio" to "Voice", "sticker" to "Stickers", "document" to "Files")
                for ((key, label) in labels) if (k.optInt(key) > 0) addView(stat(label, k.optInt(key).toString()))
            }
        }, lp())

        val top = r.optJSONArray("top")
        if (top != null && top.length() > 0) {
            content.addView(section("Most active chats"))
            content.addView(card().apply {
                for (i in 0 until top.length()) {
                    val o = top.optJSONObject(i) ?: continue
                    addView(stat(who(o) + if (o.optBoolean("group")) " (group)" else "", o.optInt("count").toString() + " msgs"))
                }
            }, lp())
        }

        content.addView(section("Calls"))
        content.addView(card().apply {
            addView(stat("Total calls", c.optInt("total").toString()))
            addView(stat("Missed", c.optInt("missed").toString(), if (c.optInt("missed") > 0) cRed else cText))
            addView(stat("Answered", c.optInt("answered").toString()))
            addView(stat("Rejected", c.optInt("rejected").toString()))
            if (c.optInt("video") > 0) addView(stat("Video calls", c.optInt("video").toString()))
            addView(stat("Time on calls", secs(c.optInt("secs"))))
        }, lp())

        val tc = r.optJSONArray("topCallers")
        if (tc != null && tc.length() > 0) {
            content.addView(section("Who called most"))
            content.addView(card().apply {
                for (i in 0 until tc.length()) {
                    val o = tc.optJSONObject(i) ?: continue
                    val missed = o.optInt("missed")
                    addView(stat(who(o), o.optInt("count").toString() + " calls" + if (missed > 0) " • $missed missed" else ""))
                }
            }, lp())
        }

        if (!r.isNull("statuses")) {
            content.addView(section("Statuses"))
            content.addView(card().apply { addView(stat("Statuses your contacts posted", r.optInt("statuses").toString())) }, lp())
        }

        var note = "Counted from what the bot saw while it was linked" + if (week) ". The app keeps the latest 400 messages per chat, so a very busy chat may show less than it really had." else "."
        if (r.optBoolean("truncated") && !week) note = "Counted from what the bot saw. A very busy chat may show less than it really had."
        if (r.optBoolean("exact")) {
            note = "Every message is counted once by the bot while it is linked."
            if (r.optBoolean("partial")) note += " Exact counting started ${fmtTime(r.optLong("trackedSince"))}; before that, only the messages the bot had kept are included."
        }
        content.addView(tv(note, 12f, cSub).apply { setPadding(px(6), px(14), px(6), 0) }, lp())
        content.addView(btn("Refresh", 1) { load() }, lp(14))
    }
}
