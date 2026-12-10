package com.shamar.videosaver

import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import org.json.JSONArray
import kotlin.concurrent.thread

/** Settings → Bots → WhatsApp Bot → Deleted messages: messages people deleted in your chats (caught while Anti delete is on). */
class BotDeletedActivity : DarkUi() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Deleted messages")
        load()
    }

    private fun load() {
        content.removeAllViews()
        content.addView(tv("Loading…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r: Bot.Resp? = try { Bot.loadDeletedMessages(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    !r.ok -> message(r.message("Could not load the deleted messages. HTTP ${r.code}"))
                    r.json.optJSONArray("deleted") == null -> message("The bot server returned an old or incomplete response. Update and restart the WhatsApp bot server, then try again.")
                    else -> show(r.json.optJSONArray("deleted") ?: JSONArray())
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
        content.addView(tv("Messages that people deleted for everyone. Only messages that came while Anti delete was on can be shown.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())
        content.addView(section("${list.length()} deleted"))
        if (list.length() == 0) {
            content.addView(card().apply { addView(tv("Nothing deleted yet. Make sure Anti delete is on (send  .antidelete on  in WhatsApp).", 14f, cSub).apply { gravity = Gravity.CENTER }) }, lp())
            return
        }
        for (i in 0 until list.length()) {
            val e = list.optJSONObject(i) ?: continue
            val kind = e.optString("kind")
            val name = e.optString("name").ifEmpty { "Unknown" }
            val where = if (e.optBoolean("group")) "  •  in " + e.optString("chat") else ""
            content.addView(card().apply {
                addView(tv(name + where, 14f, cWa, true))
                addView(tv(e.optString("text").ifEmpty { "(a $kind)" }, 15f, cText).apply { setPadding(0, px(6), 0, px(6)) })
                addView(tv("Deleted " + fmtTime(e.optLong("at")), 12f, cSub))
                setOnClickListener {
                    startActivity(Intent(this@BotDeletedActivity, ContactProfileActivity::class.java)
                        .putExtra("jid", e.optString("who")).putExtra("name", name).putExtra("pic", e.optString("pic")))
                }
            }, lp(10))
        }
    }
}
