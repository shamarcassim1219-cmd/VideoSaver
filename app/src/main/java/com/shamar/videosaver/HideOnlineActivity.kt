package com.shamar.videosaver

import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import kotlin.concurrent.thread

/**
 * Settings → Bots → WhatsApp Bot → Hide online from: pick people who should never see
 * this account as online / last seen, even while "Track online / offline" shows you online
 * to everyone else (Last Seen screen).
 */
class HideOnlineActivity : DarkUi() {
    private lateinit var numberInput: EditText
    private val OLD_SERVER = "The running bot server is outdated and does not support Hide online. Deploy the latest bot.js and server.js on the server and restart it."

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Hide online from")
        load(null)
    }

    private fun load(busyJid: String?) {
        content.removeAllViews()
        content.addView(tv(if (busyJid == null) "Loading…" else "Updating…", 14f, cSub).apply {
            gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0)
        }, lp())
        thread {
            val r = try { Bot.hiddenOnline(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message("No connection. Please try again.")
                    !r.ok -> message(r.message("Could not load this list."))
                    !r.json.has("hidden") -> message(OLD_SERVER)
                    else -> show(r.json.optJSONArray("hidden") ?: JSONArray())
                }
            }
        }
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { load(null) }, lp(10))
    }

    private fun add() {
        val jid = cleanNumber(numberInput.text.toString()) + "@s.whatsapp.net"
        if (cleanNumber(numberInput.text.toString()).length !in 9..15) { toast("Enter the number"); return }
        numberInput.setText("")
        content.removeAllViews()
        content.addView(tv("Adding…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r = try { Bot.hideOnlineAdd(this, jid) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message("No connection. Please try again.")
                    !r.ok -> { toast(r.message("Could not add this number.")); load(null) }
                    // An old bot server ignores "hide" and answers ok without a "hidden" list: don't pretend it worked.
                    !r.json.has("hidden") -> message(OLD_SERVER)
                    else -> { toast("Hidden"); show(r.json.optJSONArray("hidden") ?: JSONArray()) }
                }
            }
        }
    }

    private fun remove(jid: String) {
        content.removeAllViews()
        content.addView(tv("Updating…", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r = try { Bot.hideOnlineRemove(this, jid) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message("No connection. Please try again.")
                    !r.ok -> { toast(r.message("Could not update this.")); load(null) }
                    !r.json.has("hidden") -> message(OLD_SERVER)
                    else -> show(r.json.optJSONArray("hidden") ?: JSONArray())
                }
            }
        }
    }

    private fun show(list: JSONArray) {
        content.removeAllViews()
        content.addView(tv("People you choose here never see you online or your last seen, even when Track online/offline (Last Seen screen) shows you online to everyone else.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), px(4))
            setLineSpacing(px(2).toFloat(), 1f)
        }, lp())

        content.addView(section("Hide online from"))
        content.addView(card().apply {
            numberInput = input("Number  (071 234 5678)", phone = true)
            addView(numberInput, lp())
            addView(btn("Hide from this number", 0) { add() }, lp(12))
        }, lp(8))

        content.addView(section("${list.length()} hidden"))
        if (list.length() == 0) {
            content.addView(card().apply {
                addView(tv("Nobody is hidden yet. Everyone you message sees you online when Track online/offline is on.", 14f, cSub))
            }, lp())
            return
        }
        content.addView(card(0).apply {
            for (i in 0 until list.length()) {
                val h = list.optJSONObject(i) ?: continue
                if (i > 0) addView(View(this@HideOnlineActivity).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(70) })
                addView(row(h.optString("jid"), h.optString("name"), h.optString("pic")))
            }
        }, lp())
    }

    private fun row(jid: String, nameIn: String, pic: String) = LinearLayout(this).apply {
        val name = nameIn.ifEmpty { "+" + jid.substringBefore("@") }
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(px(14), px(12), px(12), px(12))
        addView(FrameLayout(this@HideOnlineActivity).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#3A3A3C")) }
            clipToOutline = true
            outlineProvider = ViewOutlineProvider.BACKGROUND
            addView(TextView(this@HideOnlineActivity).apply {
                text = name.firstOrNull { it.isLetterOrDigit() }?.uppercase() ?: "?"
                setTextColor(Color.WHITE); textSize = 17f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
            }, FrameLayout.LayoutParams(-1, -1))
            if (jid.endsWith("@s.whatsapp.net")) addView(ImageView(this@HideOnlineActivity).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                Avatars.loadContact(this@HideOnlineActivity, jid, this)
            }, FrameLayout.LayoutParams(-1, -1))
        }, LinearLayout.LayoutParams(px(44), px(44)))
        addView(LinearLayout(this@HideOnlineActivity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, px(8), 0)
            addView(tv(name, 15f, cText, true).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END })
            val n = jid.substringBefore("@").substringBefore(":")
            if (jid.endsWith("@s.whatsapp.net") && !name.contains(n)) addView(tv("+$n", 12f, cSub))
        }, LinearLayout.LayoutParams(0, -2, 1f))
        addView(tv("Unhide", 13f, cWa, true).apply {
            background = shape(cCard2, 12)
            setPadding(px(12), px(8), px(12), px(8))
            setOnClickListener {
                AlertDialog.Builder(this@HideOnlineActivity)
                    .setMessage("Show your online status to $name again?")
                    .setPositiveButton("Unhide") { _, _ -> remove(jid) }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
        })
    }
}
