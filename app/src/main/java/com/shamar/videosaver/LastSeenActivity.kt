package com.shamar.videosaver

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

/** Last Seen: presence history delivered by WhatsApp to the owner's own linked account. */
class LastSeenActivity : DarkUi() {
    private val handler = Handler(Looper.getMainLooper())
    private var loading = false
    private var contacts = JSONArray()
    private var selectedJid = ""
    private var connected = false
    private var watchingCount = 0
    private var onlineCount = 0
    private var trackOnline = false   // server keeps the WhatsApp account online so contact presence can be recorded
    private var lastError = ""
    private var alertMode = "both"
    private var alertPush = false
    private var alertCount = 0
    private var photoBudget = 0   // profile photos requested per screen draw (keeps WhatsApp requests low)

    private val refreshTask = object : Runnable {
        override fun run() {
            if (!alive) return
            load(false)
            handler.postDelayed(this, 10_000)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Last Seen")
        load(true)
        OnlineAlert.registerToken(this)   // lets the server push "X online ආවා" to this phone
    }

    override fun onResume() {
        super.onResume()
        handler.removeCallbacks(refreshTask)
        handler.postDelayed(refreshTask, 10_000)
    }

    override fun onPause() {
        handler.removeCallbacks(refreshTask)
        super.onPause()
    }

    private fun load(showLoading: Boolean) {
        if (loading) return
        loading = true
        if (showLoading && content.childCount == 0) {
            content.addView(tv("Loading contact presence…", 14f, cSub).apply {
                gravity = Gravity.CENTER
                setPadding(0, px(36), 0, 0)
            }, lp())
        }
        thread {
            val r = try { Bot.presence(this) } catch (_: Exception) { null }
            runOnUiThread {
                loading = false
                if (!alive) return@runOnUiThread
                when {
                    r == null -> {
                        lastError = if (Err.online(this)) "The presence service could not be reached. Check the bot server connection." else "No internet connection."
                        invalidateLivePresence()
                        if (contacts.length() == 0) renderError(lastError) else render()
                    }
                    !r.ok -> {
                        lastError = r.message("Could not load presence data. HTTP ${r.code}")
                        invalidateLivePresence()
                        if (contacts.length() == 0) renderError(lastError) else render()
                    }
                    else -> {
                        lastError = ""
                        contacts = r.json.optJSONArray("contacts") ?: JSONArray()
                        connected = r.json.optBoolean("connected")
                        watchingCount = r.json.optInt("watchingCount")
                        onlineCount = r.json.optInt("onlineCount")
                        trackOnline = r.json.optBoolean("trackOnline", false)
                        alertMode = r.json.optString("alertMode", "both")
                        alertPush = r.json.optBoolean("alertPush")
                        alertCount = r.json.optInt("alertCount")
                        render()
                    }
                }
            }
        }
    }

    private fun setTracking(on: Boolean, sw: Switch) {
        if (on == trackOnline) return
        sw.isEnabled = false
        thread {
            val r = try { Bot.presenceMode(this, on) } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r != null && r.ok) {
                    trackOnline = r.json.optBoolean("trackOnline", on)
                    render()
                    load(false)
                } else {
                    toast("Could not change this. Try again.")
                    render()
                }
            }
        }
    }

    private fun applyPresence(j: JSONObject) {
        contacts = j.optJSONArray("contacts") ?: contacts
        alertMode = j.optString("alertMode", alertMode)
        alertPush = j.optBoolean("alertPush")
        alertCount = j.optInt("alertCount")
        onlineCount = j.optInt("onlineCount")
        watchingCount = j.optInt("watchingCount")
    }

    private fun setAlert(jid: String, on: Boolean, sw: Switch?) {
        if (jid.isEmpty()) return
        sw?.isEnabled = false
        thread {
            val r = try { Bot.onlineAlert(this, jid, on) } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r != null && r.ok) {
                    if (on) { OnlineAlert.markUsed(this); OnlineAlert.registerToken(this); toast("Alert on. You will get a message when they come online.") }
                    applyPresence(r.json)
                } else toast("Could not change this. Try again.")
                render()
            }
        }
    }

    private fun cycleAlertMode() {
        val next = when (alertMode) { "both" -> "app"; "app" -> "chat"; else -> "both" }
        thread {
            val r = try { Bot.onlineAlertConfig(this, mode = next) } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r != null && r.ok) applyPresence(r.json) else toast("Could not change this. Try again.")
                render()
            }
        }
    }

    private fun invalidateLivePresence() {
        connected = false
        onlineCount = 0
        for (i in 0 until contacts.length()) {
            contacts.optJSONObject(i)?.put("state", "unknown")
        }
    }

    private fun renderError(message: String) {
        content.removeAllViews()
        content.addView(card().apply {
            addView(tv("Presence data is not available", 16f, cText, true))
            addView(tv(message, 13f, cSub).apply { setPadding(0, px(8), 0, 0) })
        }, lp(10))
        content.addView(btn("Try again", 1) { load(true) }, lp(12))
    }

    private fun render() {
        content.removeAllViews()
        photoBudget = 60
        content.addView(tv("See the contacts whose WhatsApp presence is shared with your linked account.", 13f, cSub).apply {
            setPadding(px(5), px(5), px(5), px(8))
            setLineSpacing(px(2).toFloat(), 1f)
        }, lp())

        content.addView(card().apply {
            addView(LinearLayout(this@LastSeenActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(View(this@LastSeenActivity).apply {
                    background = GradientDrawable().apply {
                        shape = GradientDrawable.OVAL
                        setColor(if (connected) cWa else cRed)
                    }
                }, LinearLayout.LayoutParams(px(9), px(9)))
                addView(tv(if (connected) " WhatsApp bot connected" else " WhatsApp bot reconnecting/offline", 14f, cText, true).apply {
                    setPadding(px(8), 0, 0, 0)
                })
            })
            addView(tv("$onlineCount online now  •  Watching $watchingCount contacts", 13f, cSub).apply {
                setPadding(0, px(9), 0, 0)
            })
            addView(tv("This screen records the contact online / offline updates that WhatsApp sends to your account.", 12f, cSub).apply {
                setPadding(0, px(7), 0, 0)
                setLineSpacing(px(2).toFloat(), 1f)
            })
            if (lastError.isNotEmpty()) addView(tv(lastError, 12f, cRed).apply { setPadding(0, px(8), 0, 0) })
        }, lp(8))

        content.addView(card().apply {
            val sw = Switch(this@LastSeenActivity).apply {
                isChecked = trackOnline
                thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
                trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
            }
            addView(LinearLayout(this@LastSeenActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(tv("Track online / offline", 15f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
                addView(sw)
            })
            addView(tv(
                if (trackOnline) "On. Your WhatsApp stays online so WhatsApp sends your contacts' online and offline times. Your contacts can see you as online while this is on."
                else "Off. Your WhatsApp stays hidden, so nobody sees you online. Turn this on to record when your contacts go online and offline.",
                12f, cSub).apply { setPadding(0, px(8), 0, 0); setLineSpacing(px(2).toFloat(), 1f) })
            sw.setOnCheckedChangeListener { _, on -> setTracking(on, sw) }
        }, lp(8))

        content.addView(card().apply {
            addView(tv("\uD83D\uDD14 Online alerts  \u2022  $alertCount contact${if (alertCount == 1) "" else "s"}", 15f, cText, true))
            val where = when (alertMode) { "app" -> "App notification only"; "chat" -> "Your own WhatsApp chat only"; else -> "App notification + own chat" }
            addView(tv("Get an \"X online ආවා\" alert when a chosen contact comes online. Long-press a contact below to turn it on or off (\uD83D\uDD14 shows next to the name).", 12f, cSub).apply {
                setPadding(0, px(8), 0, 0); setLineSpacing(px(2).toFloat(), 1f)
            })
            if (!alertPush && alertMode != "chat") addView(tv("App push is not set up on the server yet (FCM_SERVICE_ACCOUNT_JSON). Alerts go to your own chat until then.", 11f, cRed).apply {
                setPadding(0, px(6), 0, 0)
            })
            addView(btn("Send alerts to: $where", 1) { cycleAlertMode() }, lp(10))
        }, lp(8))

        if (!trackOnline) {
            content.addView(card().apply {
                addView(tv("Last seen is turned off", 15f, cText, true))
                addView(tv("While Track online / offline is off, your contacts' last seen and online status is not shown or recorded here. Turn it on above to see it.", 13f, cSub).apply {
                    setPadding(0, px(8), 0, 0); setLineSpacing(px(2).toFloat(), 1f)
                })
            }, lp(8))
            return
        }

        val online = ArrayList<JSONObject>()
        val recent = ArrayList<JSONObject>()
        val waiting = ArrayList<JSONObject>()
        for (i in 0 until contacts.length()) {
            val c = contacts.optJSONObject(i) ?: continue
            when (c.optString("state")) {
                "online" -> online.add(c)
                "offline" -> recent.add(c)
                else -> if (c.optBoolean("watching") || c.optJSONArray("events")?.length()?.let { it > 0 } == true) recent.add(c) else waiting.add(c)
            }
        }

        content.addView(section("Online now  •  ${online.size}"))
        if (online.isEmpty()) {
            content.addView(card().apply {
                addView(tv("No visible contacts online right now.", 14f, cSub))
            }, lp())
        } else addContactRows(online)

        content.addView(section("Recent activity  •  ${recent.size}"))
        if (recent.isEmpty()) {
            content.addView(card().apply { addView(tv("Online/offline updates will appear here when WhatsApp shares them.", 13f, cSub)) }, lp())
        } else addContactRows(recent)

        if (waiting.isNotEmpty()) {
            content.addView(section("Other contacts  •  ${waiting.size}"))
            addContactRows(waiting.take(80))
            if (waiting.size > 80) content.addView(tv("Showing the first 80 contacts without a presence update.", 12f, cSub).apply {
                setPadding(px(6), px(8), px(6), 0)
            }, lp())
        }

        val selected = findContact(selectedJid)
        if (selected != null) showDetails(selected)

        content.addView(btn("Refresh", 1) { load(true) }, lp(16))
        content.addView(tv("Times are recorded when WhatsApp sends the presence update to the linked bot. They may be delayed or unavailable because of WhatsApp privacy settings or connection limits.", 11f, cSub).apply {
            setPadding(px(6), px(10), px(6), 0)
            setLineSpacing(px(2).toFloat(), 1f)
        }, lp())
    }

    private fun addContactRows(items: List<JSONObject>) {
        val box = card(0)
        items.forEachIndexed { index, c ->
            if (index > 0) box.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, px(1)).apply {
                leftMargin = px(64)
            })
            box.addView(contactRow(c))
        }
        content.addView(box, lp())
    }

    private fun contactRow(c: JSONObject): View {
        val jid = c.optString("jid")
        val name = c.optString("name").ifEmpty { "+" + jid.substringBefore("@") }
        val state = c.optString("state")
        val lastState = c.optString("lastState")
        val lastAt = c.optLong("lastEventAt")
        val line = when (state) {
            "online" -> "● Online now" + if (c.optLong("onlineAt") > 0) "  •  since ${fmtTime(c.optLong("onlineAt"))}" else ""
            "offline" -> "○ Offline" + if (c.optLong("offlineAt") > 0) "  •  detected ${fmtTime(c.optLong("offlineAt"))}" else ""
            else -> when (lastState) {
                "online" -> "Last detected online" + (if (lastAt > 0) "  •  ${fmtTime(lastAt)}" else "") + "  •  not live"
                "offline" -> "Last detected offline" + (if (lastAt > 0) "  •  ${fmtTime(lastAt)}" else "") + "  •  not live"
                else -> if (c.optBoolean("watching")) "Waiting for a WhatsApp presence update" else "No presence update received yet"
            }
        }
        val tint = if (state == "online") cWa else cSub
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(13), px(14), px(13))
            val letter = name.firstOrNull { it.isLetterOrDigit() }?.uppercase() ?: "•"
            val wantPhoto = photoBudget > 0 && (jid.endsWith("@s.whatsapp.net") || jid.endsWith("@lid"))
            if (wantPhoto) photoBudget--
            addView(FrameLayout(this@LastSeenActivity).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (state == "online") Color.parseColor("#173A2A") else Color.parseColor("#303034"))
                    if (state == "online") setStroke(px(2), cWa)
                }
                clipToOutline = true
                outlineProvider = ViewOutlineProvider.BACKGROUND
                addView(tv(letter, 17f, cText, true).apply { gravity = Gravity.CENTER }, FrameLayout.LayoutParams(-1, -1))
                if (wantPhoto) addView(ImageView(this@LastSeenActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    Avatars.loadContact(this@LastSeenActivity, jid, this)
                }, FrameLayout.LayoutParams(-1, -1))
            }, LinearLayout.LayoutParams(px(42), px(42)))
            addView(LinearLayout(this@LastSeenActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, px(5), 0)
                addView(tv(if (c.optBoolean("alert")) "\uD83D\uDD14 $name" else name, 14f, cText, true).apply {
                    maxLines = 1
                    ellipsize = android.text.TextUtils.TruncateAt.END
                })
                addView(tv(line, 11f, tint).apply {
                    setPadding(0, px(4), 0, 0)
                    maxLines = 2
                })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(tv("›", 22f, cSub))
            setOnLongClickListener {   // long-press = turn "X online ආවා" alert on / off for this contact
                setAlert(jid, !c.optBoolean("alert"), null)
                true
            }
            setOnClickListener {
                startActivity(android.content.Intent(this@LastSeenActivity, ContactProfileActivity::class.java)
                    .putExtra("jid", jid).putExtra("name", name))
            }
        }
    }

    private fun findContact(jid: String): JSONObject? {
        if (jid.isEmpty()) return null
        for (i in 0 until contacts.length()) {
            val c = contacts.optJSONObject(i) ?: continue
            if (c.optString("jid") == jid) return c
        }
        return null
    }

    private fun watch(c: JSONObject) {
        val jid = c.optString("jid")
        if (jid.isEmpty()) return
        thread {
            val r = try { Bot.watchPresence(this, jid) } catch (_: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r == null || !r.ok) {
                    toast(r?.message("Could not request contact presence.") ?: "Could not reach the presence service")
                    load(false)
                } else {
                    contacts = r.json.optJSONArray("contacts") ?: contacts
                    connected = r.json.optBoolean("connected")
                    watchingCount = r.json.optInt("watchingCount")
                    onlineCount = r.json.optInt("onlineCount")
                    render()
                }
            }
        }
    }

    private fun showDetails(c: JSONObject) {
        val name = c.optString("name").ifEmpty { "+" + c.optString("jid").substringBefore("@") }
        content.addView(section("Activity details  •  $name"))
        val state = c.optString("state")
        val lastState = c.optString("lastState")
        val lastAt = c.optLong("lastEventAt")
        val stateText = when (state) {
            "online" -> "Online now"
            "offline" -> "Offline"
            else -> when (lastState) {
                "online" -> "Last detected online${if (lastAt > 0) " • ${fmtTime(lastAt)}" else ""} (not live)"
                "offline" -> "Last detected offline${if (lastAt > 0) " • ${fmtTime(lastAt)}" else ""} (not live)"
                else -> "Status not available"
            }
        }
        content.addView(card().apply {
            addView(tv(stateText, 16f, if (state == "online") cWa else cText, true))
            if (c.optLong("onlineAt") > 0) addView(tv("Last detected online: ${fmtTime(c.optLong("onlineAt"))}", 13f, cSub).apply { setPadding(0, px(8), 0, 0) })
            if (c.optLong("offlineAt") > 0) addView(tv("Last detected offline: ${fmtTime(c.optLong("offlineAt"))}", 13f, cSub).apply { setPadding(0, px(5), 0, 0) })
            addView(tv(if (c.optBoolean("watching")) "Presence updates requested" else "Not subscribed yet", 11f, cSub).apply {
                setPadding(0, px(8), 0, 0)
            })
            val alertSw = Switch(this@LastSeenActivity).apply {
                isChecked = c.optBoolean("alert")
                thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
                trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
            }
            addView(LinearLayout(this@LastSeenActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, px(12), 0, 0)
                addView(tv("\uD83D\uDD14 Alert me when $name comes online", 14f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
                addView(alertSw)
            })
            alertSw.setOnCheckedChangeListener { _, on -> setAlert(c.optString("jid"), on, alertSw) }
            addView(btn("Watch / refresh this contact", 1) { watch(c) }, lp(10))
        }, lp())

        content.addView(section("Online / offline timeline"))
        val events = c.optJSONArray("events") ?: JSONArray()
        if (events.length() == 0) {
            content.addView(card().apply {
                addView(tv("No online/offline changes have been received yet.", 13f, cSub))
                addView(tv("Keep the linked WhatsApp connected. Updates appear only when WhatsApp shares this contact's presence.", 12f, cSub).apply {
                    setPadding(0, px(6), 0, 0)
                })
            }, lp())
        } else {
            content.addView(card(14).apply {
                for (i in 0 until events.length()) {
                    val e = events.optJSONObject(i) ?: continue
                    val online = e.optString("state") == "online"
                    addView(LinearLayout(this@LastSeenActivity).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                        setPadding(0, px(8), 0, px(8))
                        addView(View(this@LastSeenActivity).apply {
                            background = GradientDrawable().apply {
                                shape = GradientDrawable.OVAL
                                setColor(if (online) cWa else cSub)
                            }
                        }, LinearLayout.LayoutParams(px(9), px(9)))
                        addView(LinearLayout(this@LastSeenActivity).apply {
                            orientation = LinearLayout.VERTICAL
                            setPadding(px(12), 0, 0, 0)
                            val label = when {
                        e.optBoolean("initial") && online -> "First detected online"
                        e.optBoolean("initial") -> "First detected offline"
                        online -> "Came online"
                        else -> "Went offline"
                    }
                    addView(tv(label, 14f, if (online) cWa else cText, true))
                            addView(tv(fmtTime(e.optLong("at")), 12f, cSub).apply { setPadding(0, px(3), 0, 0) })
                        }, LinearLayout.LayoutParams(0, -2, 1f))
                    })
                    if (i < events.length() - 1) addView(View(this@LastSeenActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, px(1)))
                }
            }, lp())
        }
    }
}
