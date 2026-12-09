package com.shamar.videosaver

import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.Switch
import android.content.res.ColorStateList
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

/**
 * WhatsApp bot tools.
 *  mode "replies"  → busy mode message + "when someone says X, reply Y"
 *  mode "schedule" → messages sent by the bot at a chosen time
 */
class BotToolsActivity : DarkUi() {
    private val mode by lazy { intent.getStringExtra("mode") ?: "replies" }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen(if (mode == "schedule") "Scheduled messages" else "Busy mode & replies")
        loading()
        load()
    }

    private fun loading() {
        content.removeAllViews()
        content.addView(LinearLayout(this).apply {
            gravity = Gravity.CENTER
            setPadding(0, px(140), 0, 0)
            addView(ProgressBar(this@BotToolsActivity).apply { indeterminateTintList = ColorStateList.valueOf(cWa) }, LinearLayout.LayoutParams(px(40), px(40)))
        }, lp())
    }

    private fun failed(msg: String) {
        content.removeAllViews()
        content.addView(card(20).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(tv(msg, 15f, cText).apply { gravity = Gravity.CENTER }, lp())
            addView(btn("Try again", 0) { loading(); load() }, lp(16))
        }, lp(40))
    }

    private fun load() {
        thread {
            val r = try { Bot.tools(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> failed(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    !r.ok -> failed(r.message(Err.SERVER))
                    mode == "schedule" -> showSchedule(r.json)
                    else -> showReplies(r.json)
                }
            }
        }
    }

    // ------------------------------------------------------------ busy mode + auto replies

    private class Row(val k: EditText, val r: EditText, val view: View)

    private fun showReplies(j: JSONObject) {
        content.removeAllViews()
        val rows = ArrayList<Row>()

        content.addView(tv("Your bot answers private chats for you. Group chats are not answered.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())

        // busy mode
        content.addView(section("Busy mode"))
        val busySw = Switch(this).apply {
            isChecked = j.optBoolean("busy")
            thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
            trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
        }
        val busyText = input("I'm busy right now. I'll reply soon.", multi = true).apply { setText(j.optString("busyText")) }
        val fwdSw = Switch(this).apply {
            isChecked = j.optBoolean("busyForward", true)
            thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
            trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
        }
        content.addView(card().apply {
            addView(LinearLayout(this@BotToolsActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(LinearLayout(this@BotToolsActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(tv("Busy mode", 15f, cText, true))
                    addView(tv("Anyone who messages you gets this reply (once every 30 minutes)", 12f, cSub).apply { setPadding(0, px(2), px(8), 0) })
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(busySw)
            })
            addView(busyText, lp(12))
            addView(LinearLayout(this@BotToolsActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, px(14), 0, 0)
                addView(LinearLayout(this@BotToolsActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(tv("Send me what I missed", 15f, cText, true))
                    addView(tv("Messages that got no auto reply are copied to your own chat (Message yourself)", 12f, cSub).apply { setPadding(0, px(2), px(8), 0) })
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(fwdSw)
            })
        }, lp())

        // busy schedule (daily window) — turn busy mode on/off automatically at set times
        val bw = j.optJSONObject("busyWindow")
        var winFrom = bw?.optInt("from", 22 * 60) ?: (22 * 60)
        var winTo = bw?.optInt("to", 6 * 60) ?: (6 * 60)
        fun hhmm(min: Int) = String.format("%02d:%02d", min / 60, min % 60)
        val schedSw = Switch(this).apply {
            isChecked = bw != null
            thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
            trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
        }
        val fromVal = tv(hhmm(winFrom), 16f, cWa, true)
        val toVal = tv(hhmm(winTo), 16f, cWa, true)
        fun pick(initial: Int, onSet: (Int) -> Unit) {
            android.app.TimePickerDialog(this, { _, h, mm -> onSet(h * 60 + mm) }, initial / 60, initial % 60, true).show()
        }
        content.addView(section("Auto busy schedule"))
        content.addView(card().apply {
            addView(LinearLayout(this@BotToolsActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(LinearLayout(this@BotToolsActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(tv("Busy automatically every day", 15f, cText, true))
                    addView(tv("Busy mode turns on and off by itself at these times (e.g. at night)", 12f, cSub).apply { setPadding(0, px(2), px(8), 0) })
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(schedSw)
            })
            addView(LinearLayout(this@BotToolsActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, px(14), 0, 0)
                addView(tv("From", 15f, cText), LinearLayout.LayoutParams(0, -2, 1f))
                addView(fromVal.apply {
                    setPadding(px(16), px(8), px(16), px(8))
                    background = shape(cCard2, 10)
                    setOnClickListener { pick(winFrom) { winFrom = it; text = hhmm(it) } }
                })
            })
            addView(LinearLayout(this@BotToolsActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, px(10), 0, 0)
                addView(tv("To", 15f, cText), LinearLayout.LayoutParams(0, -2, 1f))
                addView(toVal.apply {
                    setPadding(px(16), px(8), px(16), px(8))
                    background = shape(cCard2, 10)
                    setOnClickListener { pick(winTo) { winTo = it; text = hhmm(it) } }
                })
            })
        }, lp())

        // auto replies
        content.addView(section("Auto replies"))
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        content.addView(list, lp())
        fun addRow(k: String, r: String) {
            val kIn = input("When someone says…  (hi)").apply { setText(k) }
            val rIn = input("Reply with…  (Hi! How can I help you?)", multi = true).apply { setText(r) }
            lateinit var row: Row
            val v = card(14).apply {
                addView(tv("When someone says", 12f, cSub, true))
                addView(kIn, lp(6))
                addView(tv("Reply with", 12f, cSub, true).apply { setPadding(0, px(10), 0, 0) })
                addView(rIn, lp(6))
                addView(tv("Remove", 14f, cRed, true).apply {
                    gravity = Gravity.END
                    setPadding(0, px(12), px(4), 0)
                    setOnClickListener { list.removeView(row.view); rows.remove(row) }
                }, lp())
            }
            row = Row(kIn, rIn, v)
            rows.add(row)
            list.addView(v, lp(if (list.childCount == 0) 0 else 10))
        }
        val saved = j.optJSONArray("replies") ?: JSONArray()
        for (i in 0 until saved.length()) saved.getJSONObject(i).let { addRow(it.optString("k"), it.optString("r")) }
        if (saved.length() == 0) addRow("", "")
        content.addView(btn("+ Add a reply", 1) { if (rows.size < 50) addRow("", "") else toast("50 replies at most") }, lp(12))
        content.addView(tv("Words match even inside a sentence: “hi” also answers “Hi bro”. Busy mode answers only when no word matches.", 12f, cSub).apply {
            setPadding(px(6), px(10), px(6), 0)
        }, lp())

        content.addView(btn("Save", 0) { b ->
            val arr = JSONArray()
            for (r in rows) {
                val k = r.k.text.toString().trim(); val a = r.r.text.toString().trim()
                if (k.isNotEmpty() && a.isNotEmpty()) arr.put(JSONObject().put("k", k).put("r", a))
            }
            if (busySw.isChecked && busyText.text.isBlank()) { toast("Write your busy message first"); return@btn }
            b.isEnabled = false; b.text = "Saving…"
            thread {
                val win = if (schedSw.isChecked) JSONObject().put("from", winFrom).put("to", winTo) else null
                val r = try { Bot.setTools(this, busySw.isChecked, busyText.text.toString().trim(), fwdSw.isChecked, arr, win) } catch (e: Exception) { null }
                runOnUiThread {
                    if (!alive) return@runOnUiThread
                    b.isEnabled = true; b.text = "Save"
                    toast(when { r == null -> if (Err.online(this)) Err.SERVER else Err.NO_NET; !r.ok -> r.message(Err.SERVER); else -> "Saved" })
                }
            }
        }, lp(22))
    }

    // ------------------------------------------------------------ scheduled messages

    private fun showSchedule(j: JSONObject) {
        content.removeAllViews()
        var at = 0L
        val num = input("Number  (071 234 5678)", phone = true)
        val msg = input("Message", multi = true)
        val timeBtn = btn("Pick date and time", 1) {}
        timeBtn.setOnClickListener { pickTime(at) { t -> at = t; timeBtn.text = "⏰  " + fmtTime(t) } }

        content.addView(section("New message"))
        content.addView(card().apply {
            addView(tv("To", 12f, cSub, true))
            addView(num, lp(6))
            addView(tv("Message", 12f, cSub, true).apply { setPadding(0, px(10), 0, 0) })
            addView(msg, lp(6))
            addView(timeBtn, lp(12))
            addView(btn("Schedule", 0) { b ->
                val to = cleanNumber(num.text.toString())
                val text = msg.text.toString().trim()
                when {
                    to.length !in 9..15 -> { toast("Enter the number"); return@btn }
                    text.isEmpty() -> { toast("Write the message"); return@btn }
                    at < System.currentTimeMillis() + 30_000 -> { toast("Pick a time in the future"); return@btn }
                }
                b.isEnabled = false; b.text = "Saving…"
                thread {
                    val r = try { Bot.schedule(this@BotToolsActivity, to, text, at) } catch (e: Exception) { null }
                    runOnUiThread {
                        if (!alive) return@runOnUiThread
                        b.isEnabled = true; b.text = "Schedule"
                        when {
                            r == null -> toast(if (Err.online(this@BotToolsActivity)) Err.SERVER else Err.NO_NET)
                            !r.ok -> toast(r.message(Err.SERVER))
                            else -> { toast("Scheduled for " + fmtTime(at)); showSchedule(r.json) }
                        }
                    }
                }
            }, lp(10))
        }, lp())

        content.addView(section("Waiting to send"))
        val items = j.optJSONArray("schedules") ?: JSONArray()
        val sorted = (0 until items.length()).map { items.getJSONObject(it) }.sortedBy { it.optLong("at") }
        if (sorted.isEmpty()) {
            content.addView(tv("Nothing scheduled.", 14f, cSub).apply { setPadding(px(6), 0, 0, 0) }, lp())
        }
        for (x in sorted) {
            content.addView(card(14).apply {
                addView(tv("+" + x.optString("to") + "  •  " + fmtTime(x.optLong("at")), 13f, cWa, true))
                addView(tv(x.optString("text"), 14f, cText).apply { maxLines = 4; setPadding(0, px(6), 0, 0) })
                addView(tv("Delete", 14f, cRed, true).apply {
                    gravity = Gravity.END
                    setPadding(0, px(10), px(4), 0)
                    setOnClickListener {
                        thread {
                            val r = try { Bot.unschedule(this@BotToolsActivity, x.optString("id")) } catch (e: Exception) { null }
                            runOnUiThread {
                                if (!alive) return@runOnUiThread
                                if (r != null && r.ok) { toast("Deleted"); showSchedule(r.json) } else toast(if (Err.online(this@BotToolsActivity)) Err.SERVER else Err.NO_NET)
                            }
                        }
                    }
                }, lp())
            }, lp(10))
        }
        content.addView(tv("Your bot sends it from your WhatsApp at that time. The bot must be online then.", 12f, cSub).apply {
            setPadding(px(6), px(12), px(6), 0)
        }, lp())
    }
}
