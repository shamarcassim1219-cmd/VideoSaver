package com.shamar.videosaver

import android.app.AlertDialog
import android.app.TimePickerDialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.concurrent.thread

/**
 * Favorite chats: pick people from your contacts (or type a number with the country code), choose "all day" or a time
 * window (e.g. 10:00 AM – 12:00 PM), and get an "X online ආවා" alert when they come online inside that window.
 * Saved favorites and the alert history are listed below. Alerts are sent by the bot server (own chat and/or app push).
 */
class FavoritesActivity : DarkUi() {
    private var contacts = JSONArray()
    private var favs = JSONArray()
    private var history = JSONArray()
    private var alertMode = "both"
    private var alertPush = false
    private var kindStatus = true
    private var kindProfile = true
    private var trackOn = true            // "Track online / offline" on the Last Seen screen
    private var loading = false
    private var firstLoad = true
    private lateinit var numberInput: EditText
    private val handler = Handler(Looper.getMainLooper())
    private val subscribed = HashSet<String>()   // favorites we already asked WhatsApp presence for
    private var presenceSig = ""

    private val pollTask = object : Runnable {
        override fun run() {
            if (!alive) return
            poll()
            handler.postDelayed(this, 8_000)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Favorite chats")
        OnlineAlert.registerToken(this)
        load()
    }

    override fun onResume() {
        super.onResume()
        if (!firstLoad) load()
        handler.removeCallbacks(pollTask)
        handler.postDelayed(pollTask, 8_000)
    }

    override fun onPause() {
        handler.removeCallbacks(pollTask)
        super.onPause()
    }

    /** Same live presence the Last Seen screen shows, refreshed in the background (no flicker, no loss of typed text). */
    private fun poll() {
        if (loading || firstLoad) return
        thread {
            val r = try { Bot.presence(this) } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive || r == null || !r.ok || !r.json.has("favs")) return@runOnUiThread
                applyData(r.json)
                val sig = favSig()
                val typing = ::numberInput.isInitialized && (numberInput.hasFocus() || numberInput.text.isNotEmpty())
                if (sig != presenceSig && !typing) render()
            }
        }
    }

    private fun favSig(): String {
        val sb = StringBuilder()
        for (i in 0 until favs.length()) {
            val f = favs.optJSONObject(i) ?: continue
            sb.append(f.optString("jid")).append(f.optString("state")).append(f.optLong("onlineAt")).append(f.optLong("offlineAt")).append('|')
        }
        return sb.toString()
    }

    private fun numKey(jid: String) = jid.substringBefore("@").substringBefore(":").filter { it.isDigit() }

    /** A favorite's live state comes from the same list Last Seen uses (matched by jid or by phone number). */
    private fun mergePresence() {
        for (i in 0 until favs.length()) {
            val f = favs.optJSONObject(i) ?: continue
            val jid = f.optString("jid")
            val k = numKey(jid)
            var c: JSONObject? = null
            for (n in 0 until contacts.length()) {
                val x = contacts.optJSONObject(n) ?: continue
                val xj = x.optString("jid")
                if (xj == jid || (k.isNotEmpty() && numKey(xj) == k)) { c = x; break }
            }
            if (c == null) {
                // WhatsApp never got a presence request for this favorite: ask once (Last Seen does the same by tapping a contact)
                if (jid.isNotEmpty() && subscribed.add(jid)) thread { try { Bot.watchPresence(this, jid) } catch (_: Exception) { } }
                continue
            }
            val cs = c.optString("state")
            if (cs.isNotEmpty() && cs != "unknown") {
                f.put("state", cs)
                if (c.optLong("onlineAt") > 0) f.put("onlineAt", maxOf(f.optLong("onlineAt"), c.optLong("onlineAt")))
                if (c.optLong("offlineAt") > 0) f.put("offlineAt", maxOf(f.optLong("offlineAt"), c.optLong("offlineAt")))
            } else {
                if (f.optString("state").isEmpty() || f.optString("state") == "unknown") f.put("state", "unknown")
                if (c.optLong("onlineAt") > f.optLong("onlineAt")) f.put("onlineAt", c.optLong("onlineAt"))
            }
            f.put("lastState", c.optString("lastState"))
            f.put("lastEventAt", c.optLong("lastEventAt"))
            f.put("watching", c.optBoolean("watching"))
            if (!c.optBoolean("watching") && subscribed.add(jid)) thread { try { Bot.watchPresence(this, jid) } catch (_: Exception) { } }
        }
    }

    private fun applyData(j: JSONObject) {
        contacts = j.optJSONArray("contacts") ?: contacts
        favs = j.optJSONArray("favs") ?: JSONArray()
        history = j.optJSONArray("history") ?: JSONArray()
        alertMode = j.optString("alertMode", alertMode)
        alertPush = j.optBoolean("alertPush")
        trackOn = j.optBoolean("trackOnline", true)
        mergePresence()
        j.optJSONObject("alertKinds")?.let { kindStatus = it.optBoolean("status", true); kindProfile = it.optBoolean("profile", true) }
    }

    private fun load() {
        if (loading) return
        loading = true
        if (firstLoad) {
            content.removeAllViews()
            content.addView(tv("Loading…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        }
        thread {
            val r = try { Bot.presence(this) } catch (_: Exception) { null }
            runOnUiThread {
                loading = false
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) "The bot server could not be reached." else "No internet connection.")
                    !r.ok -> message(r.message("Could not load your favorites."))
                    !r.json.has("favs") -> message("The running bot server is outdated. Deploy the latest bot.js, server.js and fcm.js and restart it.")
                    else -> { firstLoad = false; applyData(r.json); render() }
                }
            }
        }
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { firstLoad = true; load() }, lp(10))
    }

    /** Runs a server call, then refreshes the list from its answer. */
    private fun act(ok: String?, call: () -> Bot.Resp?) {
        thread {
            val r = try { call() } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r != null && r.ok && r.json.has("favs")) { applyData(r.json); if (ok != null) toast(ok); render() }
                else { toast(r?.message("Could not do this. Try again.") ?: "Could not reach the server."); render() }
            }
        }
    }

    private fun fmtMin(m: Int): String {
        val h = m / 60; val mi = m % 60
        return String.format(Locale.US, "%d:%02d %s", if (h % 12 == 0) 12 else h % 12, mi, if (h < 12) "AM" else "PM")
    }
    private fun winText(w: JSONObject?) = if (w == null) "All day" else "${fmtMin(w.optInt("from"))} – ${fmtMin(w.optInt("to"))}"

    private fun render() {
        presenceSig = favSig()
        content.removeAllViews()
        if (!trackOn) content.addView(card().apply {
            addView(tv("Track online / offline is OFF", 15f, cRed, true))
            addView(tv("Alerts cannot work until it is switched on in Last Seen.", 12f, cSub).apply { setPadding(0, px(6), 0, 0) })
            addView(btn("Open Last Seen", 0) { startActivity(android.content.Intent(this@FavoritesActivity, LastSeenActivity::class.java)) }, lp(10))
        }, lp(8))
        content.addView(card().apply {
            addView(btn("Choose from my contacts", 0) { pickContact() })
            addView(tv("or type a number", 12f, cSub).apply { setPadding(px(4), px(14), 0, px(6)) })
            numberInput = input("071 234 5678  /  +94 71 234 5678", phone = true)
            addView(numberInput, lp())
            addView(btn("Add this number", 1) { addTyped() }, lp(10))
            addView(tv("Numbers starting with 0 are treated as Sri Lanka (+94). For other countries type the full number with + and the country code.", 11f, cSub).apply {
                setPadding(px(4), px(8), 0, 0); setLineSpacing(px(2).toFloat(), 1f)
            })
        }, lp(8))

        val where = when (alertMode) { "app" -> "App notification only"; "chat" -> "Your own WhatsApp chat only"; else -> "App notification + own chat" }
        content.addView(btn("Send alerts to: $where", 1) { cycleMode() }, lp(10))
        if (!alertPush && alertMode != "chat") content.addView(tv("App push is not set up on the server yet, so alerts go to your own chat.", 11f, cRed).apply { setPadding(px(6), px(6), px(6), 0) })

        content.addView(card().apply {
            addView(tv("Also tell me when a favorite…", 14f, cText, true))
            addView(kindRow("Posts a status", kindStatus) { on -> act(null) { Bot.favKinds(this@FavoritesActivity, on, kindProfile) } }, lp(8))
            addView(kindRow("Changes profile photo or about", kindProfile) { on -> act(null) { Bot.favKinds(this@FavoritesActivity, kindStatus, on) } }, lp(4))
        }, lp(10))

        content.addView(section("Favorites  •  ${favs.length()}"))
        if (favs.length() == 0) {
            content.addView(card().apply { addView(tv("No favorites yet. Add someone above.", 14f, cSub)) }, lp())
        } else {
            content.addView(card(0).apply {
                for (i in 0 until favs.length()) {
                    val f = favs.optJSONObject(i) ?: continue
                    if (i > 0) addView(View(this@FavoritesActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(70) })
                    addView(favRow(f))
                }
            }, lp())
        }

        content.addView(section("History  •  ${history.length()}"))
        if (history.length() == 0) {
            content.addView(card().apply { addView(tv("Alerts that were sent will be listed here.", 14f, cSub)) }, lp())
        } else {
            content.addView(card(0).apply {
                for (i in 0 until history.length()) {
                    val h = history.optJSONObject(i) ?: continue
                    if (i > 0) addView(View(this@FavoritesActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                    addView(LinearLayout(this@FavoritesActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(px(16), px(12), px(16), px(12))
                        val who = h.optString("name").ifEmpty { "+" + h.optString("jid").substringBefore("@") }
                        addView(tv(when (h.optString("kind")) {
                            "status" -> "\uD83D\uDCF8 $who posted a status"
                            "photo" -> "\uD83D\uDDBC\uFE0F $who changed their profile photo"
                            "about" -> "\u270D\uFE0F $who changed their about"
                            else -> "\uD83D\uDFE2 $who online ආවා"
                        }, 14f, cText, true))
                        addView(tv(fmtTime(h.optLong("at")), 12f, cSub).apply { setPadding(0, px(3), 0, 0) })
                    })
                }
            }, lp())
            content.addView(btn("Clear history", 2) {
                AlertDialog.Builder(this).setMessage("Clear the alert history?")
                    .setPositiveButton("Clear") { _, _ -> act("History cleared") { Bot.favClearHistory(this) } }
                    .setNegativeButton("Cancel", null).show()
            }, lp(12))
        }
    }

    private fun kindRow(label: String, on: Boolean, onChange: (Boolean) -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        val sw = android.widget.Switch(this@FavoritesActivity).apply {
            isChecked = on
            thumbTintList = android.content.res.ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
            trackTintList = android.content.res.ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
        }
        addView(tv(label, 14f, cText), LinearLayout.LayoutParams(0, -2, 1f))
        addView(sw)
        sw.setOnCheckedChangeListener { _, v -> if (v != on) onChange(v) }
    }

    private fun favRow(f: JSONObject): View {
        val jid = f.optString("jid")
        val name = f.optString("name").ifEmpty { "+" + jid.substringBefore("@") }
        val online = f.optString("state") == "online"
        val win = f.optJSONObject("win")
        val lastAt = f.optLong("lastEventAt")
        val status = when {
            online -> "● Online now" + if (f.optLong("onlineAt") > 0) "  •  since ${fmtTime(f.optLong("onlineAt"))}" else ""
            f.optString("state") == "offline" ->
                "○ Offline" + if (f.optLong("onlineAt") > 0) "  •  last online ${fmtTime(f.optLong("onlineAt"))}"
                    else if (f.optLong("offlineAt") > 0) "  •  detected ${fmtTime(f.optLong("offlineAt"))}" else ""
            f.optLong("onlineAt") > 0 -> "Last online ${fmtTime(f.optLong("onlineAt"))}"
            f.optString("lastState") == "offline" -> "Last detected offline" + (if (lastAt > 0) "  •  ${fmtTime(lastAt)}" else "")
            f.optBoolean("watching") -> "Waiting for a WhatsApp presence update"
            else -> "No online seen yet"
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(12), px(14), px(12))
            addView(FrameLayout(this@FavoritesActivity).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (online) Color.parseColor("#173A2A") else Color.parseColor("#303034"))
                    if (online) setStroke(px(2), cWa)
                }
                clipToOutline = true
                outlineProvider = ViewOutlineProvider.BACKGROUND
                addView(tv(name.firstOrNull { it.isLetterOrDigit() }?.uppercase() ?: "•", 17f, cText, true).apply { gravity = Gravity.CENTER }, FrameLayout.LayoutParams(-1, -1))
                if (jid.endsWith("@s.whatsapp.net") || jid.endsWith("@lid")) addView(ImageView(this@FavoritesActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    Avatars.loadContact(this@FavoritesActivity, jid, this)
                }, FrameLayout.LayoutParams(-1, -1))
            }, LinearLayout.LayoutParams(px(44), px(44)))
            addView(LinearLayout(this@FavoritesActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, px(6), 0)
                addView(tv(name, 15f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
                addView(tv(status, 12f, if (online) cWa else cSub).apply { setPadding(0, px(3), 0, 0) })
                addView(tv("🔔 ${winText(win)}", 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(tv("Edit", 13f, cWa, true).apply {
                background = shape(cCard2, 12); setPadding(px(12), px(8), px(12), px(8))
            })
            setOnClickListener { editFav(jid, name, win) }
        }
    }

    private fun editFav(jid: String, name: String, win: JSONObject?) {
        windowDialog("$name", win, true, { from, to ->
            act("Saved") { Bot.favWindow(this, jid, from, to) }
        }) {
            act("Removed") { Bot.onlineAlert(this, jid, false) }
        }
    }

    private fun cycleMode() {
        val next = when (alertMode) { "both" -> "app"; "app" -> "chat"; else -> "both" }
        act(null) { Bot.onlineAlertConfig(this, mode = next) }
    }

    // ---- adding ----

    /** Alerts cannot work while "Track online / offline" is off: say so and open the Last Seen screen to switch it on. */
    private fun needTracking(): Boolean {
        if (trackOn) return false
        toast("Turn on \"Track online / offline\" first. Opening Last Seen\u2026")
        startActivity(android.content.Intent(this, LastSeenActivity::class.java))
        return true
    }

    private fun addTyped() {
        if (needTracking()) return
        val raw = numberInput.text.toString().trim()
        val n = cleanNumber(raw)
        if (n.length !in 8..15) { toast("Enter the number with the country code"); return }
        windowDialog("+$n", null, false, { from, to ->
            toast("Checking the number…")
            act("Added to favorites") { Bot.favAddNumber(this, n, from, to) }
            OnlineAlert.markUsed(this)
        }, null)
    }

    private fun pickContact() {
        if (needTracking()) return
        val taken = HashSet<String>().also { for (i in 0 until favs.length()) it.add(favs.optJSONObject(i)?.optString("jid") ?: "") }
        val items = ArrayList<JSONObject>()
        for (i in 0 until contacts.length()) {
            val c = contacts.optJSONObject(i) ?: continue
            val jid = c.optString("jid")
            if (jid in taken || !(jid.endsWith("@s.whatsapp.net") || jid.endsWith("@lid"))) continue
            items.add(c)
        }
        fun label(c: JSONObject) = c.optString("name").ifEmpty { "+" + c.optString("jid").substringBefore("@") }
        items.sortWith(compareBy<JSONObject>({ !named(it) }, { label(it).lowercase() }))

        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(cCard, 20); setPadding(px(16), px(16), px(16), px(12)) }
        box.addView(tv("Choose a contact", 17f, cText, true))
        val search = input("Search name or number").apply { setSingleLine() }
        box.addView(search, lp(10))
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val scroll = ScrollView(this).apply { addView(list, FrameLayout.LayoutParams(-1, -2)) }
        box.addView(scroll, LinearLayout.LayoutParams(-1, px(380)).apply { topMargin = px(8) })
        val dlg = AlertDialog.Builder(this).setView(box).create()
        dlg.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))

        fun fill(q: String) {
            list.removeAllViews()
            val key = q.trim().lowercase()
            var shown = 0
            for (c in items) {
                val name = label(c)
                val num = c.optString("jid").substringBefore("@")
                if (key.isNotEmpty() && !name.lowercase().contains(key) && !num.contains(key)) continue
                if (++shown > 80) break
                list.addView(LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(px(8), px(11), px(8), px(11))
                    addView(tv(name, 15f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
                    if (c.optString("jid").endsWith("@s.whatsapp.net") && !name.contains(num)) addView(tv("+$num", 12f, cSub))
                    setOnClickListener {
                        dlg.dismiss()
                        windowDialog(name, null, false, { from, to ->
                            act("Added to favorites") { Bot.favAddJid(this@FavoritesActivity, c.optString("jid"), from, to) }
                            OnlineAlert.markUsed(this@FavoritesActivity)
                        }, null)
                    }
                })
                list.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1))
            }
            if (shown == 0) list.addView(tv("No contacts found. Type the number instead.", 13f, cSub).apply { setPadding(px(8), px(16), px(8), px(8)) })
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(s: Editable?) { fill(s?.toString().orEmpty()) }
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
        })
        fill("")
        dlg.show()
    }

    /** true when the contact has a saved name (so named contacts sort first). */
    private fun named(o: JSONObject) = o.optString("name").isNotEmpty() && !o.optString("name").startsWith("+")

    /** "All day" or "only between FROM and TO" (e.g. 10:00 AM – 12:00 PM). onSave gets (null, null) for all day. */
    private fun windowDialog(title: String, win: JSONObject?, existing: Boolean, onSave: (Int?, Int?) -> Unit, onRemove: (() -> Unit)?) {
        var from = win?.optInt("from", 600) ?: 600
        var to = win?.optInt("to", 720) ?: 720
        var useWin = win != null
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(cCard, 20); setPadding(px(20), px(20), px(20), px(16)) }
        box.addView(tv(title, 17f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
        box.addView(tv("Alert me when they come online:", 13f, cSub).apply { setPadding(0, px(6), 0, px(12)) })
        val modeRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val allDay = tv("All day", 14f, cText, true).apply { gravity = Gravity.CENTER; setPadding(px(10), px(12), px(10), px(12)) }
        val timed = tv("Only between", 14f, cText, true).apply { gravity = Gravity.CENTER; setPadding(px(10), px(12), px(10), px(12)) }
        modeRow.addView(allDay, LinearLayout.LayoutParams(0, -2, 1f).apply { rightMargin = px(6) })
        modeRow.addView(timed, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(6) })
        box.addView(modeRow)
        val times = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, px(12), 0, 0) }
        val fromBtn = tv("", 15f, cText, true).apply { gravity = Gravity.CENTER; background = shape(cCard2, 12); setPadding(px(10), px(12), px(10), px(12)) }
        val toBtn = tv("", 15f, cText, true).apply { gravity = Gravity.CENTER; background = shape(cCard2, 12); setPadding(px(10), px(12), px(10), px(12)) }
        times.addView(fromBtn, LinearLayout.LayoutParams(0, -2, 1f).apply { rightMargin = px(6) })
        times.addView(toBtn, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(6) })
        box.addView(times)
        val hint = tv("", 11f, cSub).apply { setPadding(px(2), px(8), 0, 0) }
        box.addView(hint)

        fun refresh() {
            allDay.background = shape(if (!useWin) cWa else cCard2, 12); allDay.setTextColor(if (!useWin) cOnWa else cText)
            timed.background = shape(if (useWin) cWa else cCard2, 12); timed.setTextColor(if (useWin) cOnWa else cText)
            times.visibility = if (useWin) View.VISIBLE else View.GONE
            fromBtn.text = "From  ${fmtMin(from)}"; toBtn.text = "To  ${fmtMin(to)}"
            hint.text = if (useWin) "You only get alerts when they come online between these times, every day." else "You get an alert every time they come online."
        }
        allDay.setOnClickListener { useWin = false; refresh() }
        timed.setOnClickListener { useWin = true; refresh() }
        fromBtn.setOnClickListener { TimePickerDialog(this, { _, h, m -> from = h * 60 + m; refresh() }, from / 60, from % 60, false).show() }
        toBtn.setOnClickListener { TimePickerDialog(this, { _, h, m -> to = h * 60 + m; refresh() }, to / 60, to % 60, false).show() }
        refresh()

        val dlg = AlertDialog.Builder(this).setView(box).create()
        dlg.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        box.addView(btn(if (existing) "Save" else "Add to favorites", 0) {
            if (useWin && from == to) { toast("Start and end time must be different"); return@btn }
            dlg.dismiss()
            if (useWin) onSave(from, to) else onSave(null, null)
        }, lp(16))
        if (existing && onRemove != null) box.addView(btn("Remove from favorites", 2) { dlg.dismiss(); onRemove() }, lp(8))
        box.addView(btn("Cancel", 1) { dlg.dismiss() }, lp(8))
        dlg.show()
    }
}
