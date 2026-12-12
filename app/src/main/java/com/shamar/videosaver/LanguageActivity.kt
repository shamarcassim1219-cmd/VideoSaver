package com.shamar.videosaver

import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import kotlin.concurrent.thread

/**
 * Settings -> Bots -> WhatsApp Bot -> Language: which language the bot replies in
 * (menu, and more commands over time). Mirrors the one-time picker the bot sends
 * on WhatsApp the first time it connects, but lets you change it anytime from here.
 */
class LanguageActivity : DarkUi() {
    private val labels = linkedMapOf(
        "en" to "English",
        "si" to "සිංහල (Sinhala)",
        "singlish" to "Singlish",
        "ta" to "தமிழ் (Tamil)",
        "tanglish" to "Tanglish"
    )
    private var current: String? = null

    private fun divider() = View(this).apply { setBackgroundColor(cLine) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Language")
        load()
    }

    private fun load() {
        content.removeAllViews()
        content.addView(tv("Loading...", 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(40), 0, 0) }, lp())
        thread {
            val r = try { Bot.language(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> message(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    // TEMP DEBUG (language rollout): show the raw code + body instead of the friendly message.
                    !r.ok -> message("DEBUG code=${r.code} body=${r.json}")
                    else -> { current = r.json.optString("lang").ifEmpty { null }; show() }
                }
            }
        }
    }

    private fun message(t: String) {
        content.removeAllViews()
        content.addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(px(20), px(40), px(20), px(12)) }, lp())
        content.addView(btn("Try again", 1) { load() }, lp(10))
    }

    private fun show() {
        content.removeAllViews()
        content.addView(tv("This is the language your bot replies in on WhatsApp (menu and more commands, as they're added). You can also change it anytime from WhatsApp by sending .language", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
            setLineSpacing(px(2).toFloat(), 1f)
        }, lp())
        content.addView(section("Choose a language"))
        content.addView(card(0).apply {
            labels.entries.forEachIndexed { idx, (code, label) ->
                if (idx > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                val selected = code == current
                addView(LinearLayout(this@LanguageActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(16), px(14), px(16), px(14))
                    isClickable = true
                    isFocusable = true
                    addView(tv(label, 15f, if (selected) cWa else cText), LinearLayout.LayoutParams(0, -2, 1f))
                    if (selected) addView(tv("Current", 12f, cWa))
                    setOnClickListener { pick(code, label) }
                }, LinearLayout.LayoutParams(-1, -2))
            }
        }, lp(10))
    }

    private fun pick(code: String, label: String) {
        if (code == current) return
        content.addView(tv("Saving...", 13f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(10), 0, 0) }, lp())
        thread {
            val r = try { Bot.setLanguage(this, code) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r != null && r.ok) { current = code; show() }
                else message(r?.message("Could not change the language.") ?: (if (Err.online(this)) Err.SERVER else Err.NO_NET))
            }
        }
    }
}
