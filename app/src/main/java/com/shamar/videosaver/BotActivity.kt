package com.shamar.videosaver

import android.animation.Animator
import android.animation.ObjectAnimator
import android.animation.PropertyValuesHolder
import android.animation.ValueAnimator
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.animation.AccelerateDecelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import android.view.animation.OvershootInterpolator
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread
import kotlin.random.Random

/**
 * Settings → Bots → WhatsApp Bot.
 * welcome animation → number → pairing code → dashboard (live status, every feature as a switch, commands, about, unlink).
 * A feature switched off here is also blocked when someone types its command in WhatsApp (the server enforces it).
 */
class BotActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#000000")
    private val cCard = Color.parseColor("#1C1C1E")
    private val cCard2 = Color.parseColor("#2C2C2E")
    private val cLine = Color.parseColor("#2C2C2E")
    private val cText = Color.parseColor("#FFFFFF")
    private val cSub = Color.parseColor("#8E8E93")
    private val cWa = Color.parseColor("#25D366")
    private val cWaDark = Color.parseColor("#0B3D22")
    private val cOnWa = Color.parseColor("#04220F")
    private val cOrange = Color.parseColor("#FF9F0A")
    private val cRed = Color.parseColor("#FF453A")
    private val credit = "TS TEAM"

    private lateinit var topBar: View
    private lateinit var content: LinearLayout
    private lateinit var scroll: ScrollView
    private lateinit var stage: FrameLayout
    private val ui = Handler(Looper.getMainLooper())
    private var loop: Runnable? = null
    private val running = ArrayList<Animator>()
    private var screen = ""
    private var info: JSONObject? = null
    private var pairDeadline = 0L
    private var shownCode = ""
    private var alive = true
    private var offSig = ""
    private var adding = false   // adding the 2nd number (number -> bot key -> code)

    private var pill: TextView? = null
    private var uptimeText: TextView? = null
    private var uptimeBaseSec = -1L      // uptime the server last reported, in seconds (-1 = none)
    private var uptimeAt = 0L            // phone clock when that was reported
    private var uptimeLive = false       // only counts up while the bot is connected

    /** "1d 2h 3m 4s" / "0h 0m 13s" -> seconds, or -1. */
    private fun parseUptime(t: String): Long {
        var total = 0L; var any = false
        Regex("(\\d+)\\s*([dhms])").findAll(t).forEach {
            val n = it.groupValues[1].toLongOrNull() ?: return@forEach
            any = true
            total += n * when (it.groupValues[2]) { "d" -> 86400L; "h" -> 3600L; "m" -> 60L; else -> 1L }
        }
        return if (any) total else -1
    }

    private fun fmtUptime(sec: Long): String {
        var s = sec
        val d = s / 86400; s %= 86400
        val h = s / 3600; s %= 3600
        val m = s / 60; s %= 60
        return (if (d > 0) "${d}d " else "") + "${h}h ${m}m ${s}s"
    }

    /** Called every second: the uptime counts up live between server updates. */
    private fun tickUptime() {
        val tv = uptimeText ?: return
        if (!uptimeLive || uptimeBaseSec < 0) return
        val extra = (android.os.SystemClock.elapsedRealtime() - uptimeAt) / 1000
        tv.text = "Uptime  " + fmtUptime(uptimeBaseSec + extra)
    }
    private var countdown: TextView? = null

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun shape(fill: Int, r: Int, stroke: Int = 0) = GradientDrawable().apply {
        setColor(fill); cornerRadius = px(r).toFloat()
        if (stroke != 0) setStroke(px(1), stroke)
    }

    private fun oval(fill: Int, stroke: Int = 0) = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setColor(fill)
        if (stroke != 0) setStroke(px(2), stroke)
    }

    private fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    /** kind: 0 = green, 1 = grey, 2 = red */
    private fun btn(t: String, kind: Int, onClick: (TextView) -> Unit): TextView {
        val fill = when (kind) { 0 -> cWa; 2 -> Color.parseColor("#3A1714"); else -> cCard2 }
        val fg = when (kind) { 0 -> cOnWa; 2 -> cRed; else -> cText }
        return tv(t, 15f, fg, true).apply {
            gravity = Gravity.CENTER
            background = shape(fill, 14)
            setPadding(px(14), px(14), px(14), px(14))
            setOnClickListener { onClick(this) }
        }
    }

    private fun lp(top: Int = 0, w: Int = -1, h: Int = -2) = LinearLayout.LayoutParams(w, h).apply { topMargin = px(top) }

    private fun card(pad: Int = 16) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = shape(cCard, 18)
        setPadding(px(pad), px(pad), px(pad), px(pad))
    }

    private fun section(t: String) = tv(t.uppercase(), 12f, cSub, true).apply {
        letterSpacing = 0.08f
        setPadding(px(6), px(22), 0, px(8))
    }

    private fun divider() = View(this).apply { setBackgroundColor(cLine) }

    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_SHORT).show()

    private fun botIcon(size: Int) = FrameLayout(this).apply {
        background = oval(cWa)
        addView(ImageView(this@BotActivity).apply {
            setImageResource(R.drawable.ic_wa_bot)
            setColorFilter(cOnWa)
        }, FrameLayout.LayoutParams(px(size * 55 / 100), px(size * 55 / 100), Gravity.CENTER))
    }

    private fun keep(a: Animator): Animator { running.add(a); return a }

    // ------------------------------------------------------------------ lifecycle

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(16), px(4), px(16), px(28)) }
        scroll = ScrollView(this).apply { addView(content, FrameLayout.LayoutParams(-1, -2)) }
        stage = FrameLayout(this).apply { visibility = View.GONE }
        val back = tv("‹", 30f, cText, true).apply {
            setPadding(px(8), 0, px(14), px(4)); setOnClickListener { finish() }
        }
        topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(12), px(14), px(8))
            addView(back)
            addView(tv("WhatsApp Bot", 20f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
        }
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(cBg)
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(topBar, LinearLayout.LayoutParams(-1, -2))
                addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
            }, FrameLayout.LayoutParams(-1, -1))
            addView(stage, FrameLayout.LayoutParams(-1, -1))
        })

        when {
            !Bot.configured() -> showMessage("Bot server not set",
                "Add the bot server address in Bot.kt (Bot.SERVER) and build the app again.", null)
            Bot.linked(this) -> { showLoading("Checking your bot…"); refresh() }
            else -> { showWelcome(); loadInfo() }
        }
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
        License.watch(this)
        if (screen == "pair" || screen == "dash") startLoop()
    }

    override fun onPause() {
        stopLoop()
        License.unwatch()
        super.onPause()
    }

    override fun onDestroy() {
        alive = false
        stopLoop()
        stopAnims()
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (adding && (screen == "number" || screen == "needkey")) { cancelAdd(); return }
        if (screen == "number") { showWelcome(); return }
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }

    private fun stopAnims() {
        running.forEach { it.cancel() }
        running.clear()
    }

    private fun startLoop() {
        stopLoop()
        val r = object : Runnable {
            var n = 0
            override fun run() {
                if (!alive) return
                when (screen) {
                    "pair" -> { updateCountdown(); if (n % 2 == 0) refresh() }
                    "dash" -> { tickUptime(); if (n > 0 && n % (if (pill?.text?.toString()?.contains("Online") == true) 20 else 5) == 0) refresh() }
                }
                n++
                ui.postDelayed(this, 1000)
            }
        }
        loop = r
        ui.postDelayed(r, 1000)
    }

    private fun stopLoop() { loop?.let { ui.removeCallbacks(it) }; loop = null }

    // ------------------------------------------------------------------ server

    private fun loadInfo() {
        if (info != null) return
        thread {
            val r = try { Bot.info() } catch (e: Exception) { null }
            if (r != null && r.ok) runOnUiThread { info = r.json }
        }
    }

    private fun refresh() {
        thread {
            if (info == null) info = try { Bot.info().takeIf { it.ok }?.json } catch (e: Exception) { null }
            val r = try { Bot.status(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (adding && (screen == "number" || screen == "needkey")) return@runOnUiThread
                if (r == null) {
                    if (screen == "loading") showMessage(if (Err.online(this)) "Server error" else "No internet connection", Err.TRY) {
                        showLoading("Checking your bot…"); refresh()
                    } else if (pill != null) setPill("Server unreachable", cSub)
                    return@runOnUiThread
                }
                if (r.code == 401) {
                    dropActive("Your bot session ended. Link it again."); return@runOnUiThread
                }
                when (r.json.optString("status")) {
                    "need_key" -> if (screen != "needkey") showNeedKey(Bot.number(this), false)
                    "disabled" -> showMessage("Bot turned off",
                        "The Vidro team turned off this bot. Contact $credit if you think this is a mistake.", null)
                    "connected", "reconnecting", "offline", "starting" -> {
                        // a code was asked for but not used yet: stay on the code screen, don't jump to the dashboard
                        if (r.json.optString("status") != "connected" && !Bot.confirmed(this) && screen != "dash") {
                            if (screen == "loading") {
                                showLoading("Waiting for the code…")
                                content.postDelayed({ if (alive && screen == "loading") refresh() }, 2000)
                            }
                            return@runOnUiThread
                        }
                        Bot.setConfirmed(this, true)
                        if (screen == "dash") {
                            if (offTools(r.json).sorted().joinToString(",") != offSig) showDash(r.json) else updateDash(r.json)
                        } else {
                            if (screen == "pair") toast("Bot linked")
                            showDash(r.json)
                        }
                    }
                    "pairing" -> {
                        val code = r.json.optString("code")
                        if (screen != "pair") {
                            if (code.isEmpty()) showLoading("Waiting for the code…") else showPair(code)
                        } else if (code.isNotEmpty() && code != shownCode) {
                            // the server asked WhatsApp for a fresh code (the old socket dropped): show the new one
                            showPair(code)
                            toast("New code, use this one")
                        }
                    }
                    "not_linked", "logged_out", "expired" -> {
                        dropActive(if (screen == "pair") "The code expired. Get a new one." else null)
                    }
                    else -> {
                        // an empty / unknown status (server restarting, session still starting after the link):
                        // keep the link and keep showing the status instead of throwing it away
                        if (Bot.confirmed(this) || screen == "dash") {
                            if (screen == "dash") setPill("Reconnecting", cOrange) else showDash(r.json)
                        } else if (screen == "loading") showLoading("Opening your bot…")
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ screens

    private fun reset(name: String) {
        screen = name
        pill = null; uptimeText = null; countdown = null
        stopAnims()
        stage.removeAllViews()
        stage.visibility = View.GONE
        topBar.visibility = View.VISIBLE
        content.removeAllViews()
        scroll.scrollTo(0, 0)
    }

    private fun showLoading(t: String) {
        reset("loading")
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(0, px(140), 0, 0)
            addView(ProgressBar(this@BotActivity).apply { indeterminateTintList = ColorStateList.valueOf(cWa) }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) })
        }, lp())
    }

    private fun showMessage(title: String, msg: String, retry: (() -> Unit)?) {
        reset("message")
        content.addView(card(20).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(botIcon(64), LinearLayout.LayoutParams(px(64), px(64)))
            addView(tv(title, 18f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) }, lp())
            addView(tv(msg, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(6), 0, 0) }, lp())
            if (retry != null) addView(btn("Try again", 0) { retry() }, lp(18))
        }, lp(40))
    }

    // ---------- 0) welcome animation

    private fun showWelcome() {
        reset("welcome")
        topBar.visibility = View.GONE
        stage.visibility = View.VISIBLE
        val w = resources.displayMetrics.widthPixels
        val h = resources.displayMetrics.heightPixels

        // floating feature bubbles drifting up behind everything
        val chips = listOf("", "", "", "", "", "", "", "", "", "")
        for (i in 0 until 14) {
            val chip = tv(chips[i % chips.size], 16f + Random.nextInt(10), cText).apply {
                gravity = Gravity.CENTER
                background = oval(Color.parseColor("#14FFFFFF"))
                alpha = 0f
            }
            val size = px(38 + Random.nextInt(22))
            stage.addView(chip, FrameLayout.LayoutParams(size, size).apply {
                leftMargin = Random.nextInt((w - size).coerceAtLeast(1)); topMargin = h
            })
            keep(ObjectAnimator.ofPropertyValuesHolder(chip,
                PropertyValuesHolder.ofFloat(View.TRANSLATION_Y, 0f, -(h + size * 2).toFloat()),
                PropertyValuesHolder.ofFloat(View.ALPHA, 0f, 0.9f, 0.9f, 0f),
                PropertyValuesHolder.ofFloat(View.ROTATION, -25f + Random.nextInt(50), 25f - Random.nextInt(50))
            ).apply {
                duration = 5200L + Random.nextInt(3500)
                startDelay = Random.nextLong(0, 4000)
                repeatCount = ValueAnimator.INFINITE
                interpolator = LinearInterpolator()
                start()
            })
        }

        val center = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        // logo with pulsing rings
        val logoBox = FrameLayout(this)
        for (i in 0 until 3) {
            val ring = View(this).apply { background = oval(Color.TRANSPARENT, cWa); alpha = 0f }
            logoBox.addView(ring, FrameLayout.LayoutParams(px(110), px(110), Gravity.CENTER))
            keep(ObjectAnimator.ofPropertyValuesHolder(ring,
                PropertyValuesHolder.ofFloat(View.SCALE_X, 0.9f, 2.1f),
                PropertyValuesHolder.ofFloat(View.SCALE_Y, 0.9f, 2.1f),
                PropertyValuesHolder.ofFloat(View.ALPHA, 0.7f, 0f)
            ).apply {
                duration = 2400; startDelay = 700L + i * 800L
                repeatCount = ValueAnimator.INFINITE
                interpolator = DecelerateInterpolator()
                start()
            })
        }
        val logo = botIcon(110).apply { scaleX = 0f; scaleY = 0f; rotation = -120f }
        logoBox.addView(logo, FrameLayout.LayoutParams(px(110), px(110), Gravity.CENTER))
        center.addView(logoBox, LinearLayout.LayoutParams(px(240), px(240)))
        keep(ObjectAnimator.ofPropertyValuesHolder(logo,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 0f, 1f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 0f, 1f),
            PropertyValuesHolder.ofFloat(View.ROTATION, -120f, 0f)
        ).apply { duration = 900; startDelay = 150; interpolator = OvershootInterpolator(2.2f); start() })
        // gentle float after it lands
        keep(ObjectAnimator.ofFloat(logo, View.TRANSLATION_Y, 0f, -px(8).toFloat(), 0f).apply {
            duration = 2600; startDelay = 1100; repeatCount = ValueAnimator.INFINITE
            interpolator = AccelerateDecelerateInterpolator(); start()
        })

        // title typed in, letter by letter
        val fullTitle = "WhatsApp Bot"
        val title = tv("", 30f, cText, true).apply { gravity = Gravity.CENTER }
        center.addView(title, LinearLayout.LayoutParams(-1, -2).apply { topMargin = -px(30) })
        keep(ValueAnimator.ofInt(0, fullTitle.length).apply {
            duration = 700; startDelay = 900
            addUpdateListener { title.text = fullTitle.substring(0, it.animatedValue as Int) }
            start()
        })

        val sub = tv("Your own WhatsApp bot, right inside Vidro", 14f, Color.parseColor("#B8E8CB")).apply {
            gravity = Gravity.CENTER; alpha = 0f; translationY = px(14).toFloat()
        }
        center.addView(sub, lp(8))
        sub.animate().alpha(1f).translationY(0f).setStartDelay(1600).setDuration(500).start()

        // "made by TS TEAM" with letters snapping together
        val made = tv("MADE BY $credit", 12f, cWa, true).apply {
            gravity = Gravity.CENTER
            background = shape(Color.parseColor("#1A25D366"), 20, Color.parseColor("#5525D366"))
            setPadding(px(16), px(7), px(16), px(7))
            alpha = 0f
            letterSpacing = 0.9f
        }
        center.addView(made, lp(18, -2))
        keep(ValueAnimator.ofFloat(0.9f, 0.18f).apply {
            duration = 900; startDelay = 2000
            interpolator = DecelerateInterpolator()
            addUpdateListener { made.letterSpacing = it.animatedValue as Float; made.alpha = (1f - (made.letterSpacing - 0.18f) / 0.72f).coerceIn(0f, 1f) }
            start()
        })
        // shine pulse on the badge
        keep(ObjectAnimator.ofPropertyValuesHolder(made,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 1f, 1.06f, 1f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 1f, 1.06f, 1f)
        ).apply { duration = 1800; startDelay = 3000; repeatCount = ValueAnimator.INFINITE; start() })

        stage.addView(center, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER).apply { bottomMargin = px(70) })

        // continue button slides up
        val go = btn("Continue", 0) { showAgreement() }.apply { alpha = 0f; translationY = px(60).toFloat() }
        stage.addView(go, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            leftMargin = px(22); rightMargin = px(22); bottomMargin = px(34)
        })
        go.animate().alpha(1f).translationY(0f).setStartDelay(2700).setDuration(600)
            .setInterpolator(OvershootInterpolator(1.4f)).start()

    }

    // ---------- 1) number

    // ---------- 1a) agreement (shown once, before linking) ----------
    private fun showAgreement() {
        if (Bot.agreed(this)) { showNumber(null); return }
        reset("agree")
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(cWaDark, cCard)).apply { cornerRadius = px(20).toFloat() }
            setPadding(px(16), px(16), px(16), px(16))
            addView(botIcon(52), LinearLayout.LayoutParams(px(52), px(52)))
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(14), 0, 0, 0)
                addView(tv("Before you link", 18f, cText, true))
                addView(tv("Please read and agree", 13f, Color.parseColor("#B8E8CB")).apply { setPadding(0, px(3), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }, lp(6))

        content.addView(section("Terms"))
        content.addView(card(16).apply {
            listOf(
                "This is an unofficial WhatsApp bot. It connects as a linked device on your WhatsApp.",
                "WhatsApp may ban or block numbers that use unofficial tools. If your number gets banned, that is your own responsibility — we are not responsible for it.",
                "Use a spare number if you can. Do not use it to spam people.",
                "You can unlink the bot any time from here or from WhatsApp → Linked devices.",
                "By agreeing, you confirm this is your own WhatsApp number and you are linking it yourself."
            ).forEachIndexed { i, s ->
                addView(LinearLayout(this@BotActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    setPadding(0, if (i == 0) 0 else px(12), 0, 0)
                    addView(tv("•", 14f, cWa, true))
                    addView(tv(s, 13f, cSub).apply { setPadding(px(10), 0, 0, 0) }, LinearLayout.LayoutParams(0, -2, 1f))
                })
            }
        }, lp())

        var checked = false
        lateinit var agreeBtn: TextView
        val box = tv("", 16f, cWa, true).apply { gravity = Gravity.CENTER }
        fun paintBox() {
            box.text = if (checked) "✓" else ""
            box.background = shape(if (checked) cWa else cCard2, 6, if (checked) 0 else 1)
            agreeBtn.alpha = if (checked) 1f else 0.5f
        }
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(6), px(18), px(6), 0)
            isClickable = true
            addView(box, LinearLayout.LayoutParams(px(26), px(26)))
            addView(tv("I have read and I agree to these terms.", 14f, cText).apply { setPadding(px(12), 0, 0, 0) }, LinearLayout.LayoutParams(0, -2, 1f))
            setOnClickListener { checked = !checked; paintBox() }
        }, lp())

        agreeBtn = btn("Agree & continue", 0) {
            if (!checked) { toast("Please tick the box to agree"); return@btn }
            Bot.setAgreed(this)
            showNumber(null)
        }
        content.addView(agreeBtn, lp(20))
        paintBox()
        content.addView(tv("Made by $credit", 12f, Color.parseColor("#636366"), true).apply {
            gravity = Gravity.CENTER; setPadding(0, px(22), 0, 0)
        }, lp())
    }

    private fun showNumber(note: String?) {
        reset("number")
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(cWaDark, cCard)).apply { cornerRadius = px(20).toFloat() }
            setPadding(px(16), px(16), px(16), px(16))
            addView(botIcon(52), LinearLayout.LayoutParams(px(52), px(52)))
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(14), 0, 0, 0)
                addView(tv(if (adding) "Add another number" else "Link your WhatsApp", 18f, cText, true))
                addView(tv(if (adding) "Number 2 of ${Bot.MAX_NUMBERS} • needs a bot key" else "Step 1 of 2 • Enter your number", 13f, Color.parseColor("#B8E8CB")).apply { setPadding(0, px(3), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }, lp(6))

        val cc = EditText(this).apply {
            setText("+94"); textSize = 16f; setTextColor(cText); gravity = Gravity.CENTER
            inputType = InputType.TYPE_CLASS_PHONE
            background = shape(cCard2, 12)
            setPadding(px(6), px(12), px(6), px(12))
        }
        val phone = EditText(this).apply {
            hint = "71 234 5678"; textSize = 16f; setTextColor(cText); setHintTextColor(Color.parseColor("#636366"))
            inputType = InputType.TYPE_CLASS_PHONE
            background = shape(cCard2, 12)
            setPadding(px(14), px(12), px(14), px(12))
        }
        val err = tv("", 13f, cRed).apply { visibility = View.GONE; setPadding(px(2), px(10), 0, 0) }
        if (note != null) { err.text = note; err.setTextColor(cOrange); err.visibility = View.VISIBLE }

        content.addView(section("Your WhatsApp number"))
        content.addView(card().apply {
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                addView(cc, LinearLayout.LayoutParams(px(76), -2))
                addView(phone, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(8) })
            })
            addView(err, lp())
            addView(btn("Get pairing code", 0) { b ->
                val code = cc.text.toString().filter { it.isDigit() }
                var local = phone.text.toString().filter { it.isDigit() }
                if (local.startsWith(code) && local.length > 9) local = local.removePrefix(code)
                local = local.trimStart('0')
                val full = code + local
                if (code.isEmpty() || local.length < 7 || full.length !in 9..15) {
                    err.text = "Enter your WhatsApp number with the country code."
                    err.setTextColor(cRed); err.visibility = View.VISIBLE
                    return@btn
                }
                (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(phone.windowToken, 0)
                err.visibility = View.GONE
                if (adding) {
                    if (Bot.accounts(this@BotActivity).any { it.number == full }) {
                        err.text = "This number is already added."; err.setTextColor(cRed); err.visibility = View.VISIBLE
                        return@btn
                    }
                    // the 2nd number is locked until a bot key is entered for it
                    if (!Bot.isKeyed(this@BotActivity, full)) { showNeedKey(full, true, true); return@btn }
                }
                b.isEnabled = false; b.text = "Getting your code…"; b.alpha = 0.7f
                requestCode(full) { msg ->
                    b.isEnabled = true; b.text = "Get pairing code"; b.alpha = 1f
                    err.text = msg; err.setTextColor(cRed); err.visibility = View.VISIBLE
                }
            }, lp(14))
        }, lp())

        content.addView(section("Good to know"))
        content.addView(card(14).apply {
            listOf(
                "The bot joins your WhatsApp as a linked device.",
                "You can unlink it any time from here or from WhatsApp → Linked devices.",
                "It is an unofficial WhatsApp bot, so a spare number is the safest choice."
            ).forEachIndexed { i, s ->
                addView(LinearLayout(this@BotActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    setPadding(0, if (i == 0) 0 else px(10), 0, 0)
                    addView(tv("•", 14f, cWa, true))
                    addView(tv(s, 13f, cSub).apply { setPadding(px(10), 0, 0, 0) }, LinearLayout.LayoutParams(0, -2, 1f))
                })
            }
        }, lp())
        content.addView(tv("Made by $credit", 12f, Color.parseColor("#636366"), true).apply {
            gravity = Gravity.CENTER; setPadding(0, px(22), 0, 0)
        }, lp())
    }

    private fun requestCode(number: String, onError: (String) -> Unit) {
        thread {
            val r = try { Bot.pair(this, number) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> onError(if (Err.online(this)) Err.SERVER else Err.NO_NET)
                    r.json.optString("error") == "need_key" -> showNeedKey(number, true)
                    r.json.optString("error") == "need_ads" -> thread {
                        // the number of ads is the one set in the admin panel (Free keys)
                        val fi = FreeKey.status(applicationContext)
                        runOnUiThread { if (alive) showFreeDay(number, fi?.ads ?: r.json.optInt("ads", 3)) }
                    }
                    !r.ok -> onError(r.message(Err.SERVER))
                    else -> {
                        adding = false
                        Bot.save(this, number, r.json.optString("token"))
                        if (r.json.optString("status") == "pairing") {
                            pairDeadline = System.currentTimeMillis() + r.json.optLong("expiresIn", 180) * 1000
                            showPair(r.json.optString("code"))
                        } else { showLoading("Opening your bot…"); refresh() }
                    }
                }
            }
        }
    }

    // ---------- 2) pairing code

    private fun showPair(code: String) {
        reset("pair")
        shownCode = code
        if (pairDeadline < System.currentTimeMillis()) pairDeadline = System.currentTimeMillis() + 170_000
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, px(10), 0, 0)
            addView(botIcon(60), LinearLayout.LayoutParams(px(60), px(60)))
            addView(tv("Enter this code in WhatsApp", 19f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(12), 0, 0) })
            addView(tv("Step 2 of 2 • +" + Bot.number(this@BotActivity), 13f, cSub).apply { setPadding(0, px(4), 0, 0) })
        }, lp())

        val codeView = tv(code, 34f, cWa, true).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            letterSpacing = 0.12f
            gravity = Gravity.CENTER
            setPadding(0, px(22), 0, px(22))
            background = shape(cCard, 18, Color.parseColor("#1F6B3D"))
            setOnClickListener { copy(code) }
            scaleX = 0.85f; scaleY = 0.85f; alpha = 0f
        }
        content.addView(codeView, lp(18))
        codeView.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(420).setInterpolator(OvershootInterpolator(2f)).start()

        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(btn("Copy", 1) { copy(code) }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(btn("Open WhatsApp", 0) { openWhatsApp() }, LinearLayout.LayoutParams(0, -2, 1.4f).apply { leftMargin = px(10) })
        }, lp(12))

        val cd = tv("", 13f, cSub, true)
        countdown = cd
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            addView(ProgressBar(this@BotActivity).apply { indeterminateTintList = ColorStateList.valueOf(cWa) }, LinearLayout.LayoutParams(px(16), px(16)))
            addView(cd, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = px(8) })
        }, lp(16))
        updateCountdown()

        content.addView(section("How to link"))
        val steps = listOf(
            "Open WhatsApp and tap ⋮ (top right) → Linked devices",
            "Tap “Link a device”",
            "Tap “Link with phone number instead”",
            "Type the code above. This screen opens your bot by itself."
        )
        content.addView(card(14).apply {
            steps.forEachIndexed { i, s ->
                addView(LinearLayout(this@BotActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(0, if (i == 0) 0 else px(12), 0, 0)
                    addView(tv("${i + 1}", 13f, cOnWa, true).apply {
                        gravity = Gravity.CENTER
                        background = oval(cWa)
                    }, LinearLayout.LayoutParams(px(24), px(24)))
                    addView(tv(s, 14f, cText).apply { setPadding(px(12), 0, 0, 0) }, LinearLayout.LayoutParams(0, -2, 1f))
                })
            }
        }, lp())

        content.addView(tv("Cancel", 15f, cSub, true).apply {
            gravity = Gravity.CENTER
            setPadding(0, px(18), 0, px(6))
            setOnClickListener { stopLoop(); dropActive(null, true) }
        }, lp(6))
        startLoop()
    }

    private fun updateCountdown() {
        val left = ((pairDeadline - System.currentTimeMillis()) / 1000).coerceAtLeast(0)
        countdown?.text = "Waiting for you to link…  %d:%02d".format(left / 60, left % 60)
        if (left == 0L && screen == "pair") { stopLoop(); dropActive("The code expired. Get a new one.") }
    }

    private fun copy(code: String) {
        (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager)
            .setPrimaryClip(ClipData.newPlainText("Pairing code", code.replace("-", "")))
        toast("Code copied")
    }

    private fun openWhatsApp() {
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            val i = packageManager.getLaunchIntentForPackage(pkg)
            if (i != null) { startActivity(i); return }
        }
        toast("WhatsApp isn't installed")
    }

    // ---------- 3) dashboard

    private fun setPill(t: String, color: Int) {
        pill?.apply {
            text = "●  $t"
            setTextColor(color)
            background = shape(Color.argb(40, Color.red(color), Color.green(color), Color.blue(color)), 20)
        }
    }

    /** Tools the Vidro admin switched off (for everybody or for this number). */
    private fun offTools(j: JSONObject): Set<String> {
        val a = j.optJSONArray("toolsOff") ?: return emptySet()
        return (0 until a.length()).map { a.optString(it) }.toSet()
    }

    private fun updateDash(j: JSONObject) {
        when (j.optString("status")) {
            "connected" -> setPill("Online", cWa)
            "reconnecting", "starting" -> setPill("Reconnecting", cOrange)
            else -> setPill("Offline", cSub)
        }
        uptimeText?.text = if (j.optString("uptime").isNotEmpty()) "Uptime  " + j.optString("uptime") else ""
        uptimeBaseSec = parseUptime(j.optString("uptime"))
        uptimeAt = android.os.SystemClock.elapsedRealtime()
        uptimeLive = j.optString("status") == "connected"
    }

    private fun showDash(j: JSONObject) {
        reset("dash")
        val settings = j.optJSONObject("settings") ?: JSONObject()
        val inf = info

        val pillView = tv("", 12f, cWa, true).apply { setPadding(px(10), px(4), px(10), px(4)) }
        val upView = tv("", 12f, cSub).apply { setPadding(0, px(6), 0, 0) }
        pill = pillView
        uptimeText = upView
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(cWaDark, cCard)).apply { cornerRadius = px(22).toFloat() }
            setPadding(px(16), px(18), px(16), px(18))
            addView(botIcon(56), LinearLayout.LayoutParams(px(56), px(56)))
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(14), 0, 0, 0)
                addView(tv(j.optString("name").ifEmpty { "Your bot" }, 18f, cText, true).apply { maxLines = 1 })
                addView(tv("+" + Bot.number(this@BotActivity), 13f, Color.parseColor("#B8E8CB")).apply { setPadding(0, px(2), 0, 0) })
                addView(pillView, lp(8, -2))
                addView(upView)
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }, lp(6))
        updateDash(j)
        planCard(j.optJSONObject("plan"))?.let { content.addView(it, lp(10)) }

        content.addView(tv("Type  ${inf?.optString("prefix")?.ifEmpty { null } ?: "."}menu  in any WhatsApp chat to see every command. Anything you turn off here is blocked in WhatsApp too.", 12f, cSub).apply {
            setPadding(px(6), px(10), px(6), 0)
            setLineSpacing(px(2).toFloat(), 1f)
        }, lp())

        addNumbersCard()

        // tools: busy mode & replies, scheduled messages, call reminders, calls, statuses
        // (the Vidro admin can switch any of them off: they are hidden here, and the server refuses them too)
        val toolsOff = offTools(j)
        offSig = toolsOff.sorted().joinToString(",")
        fun go(c: Class<*>, mode: String? = null, locked: Boolean = false) = {
            startActivity(Intent(this@BotActivity, c).apply { if (mode != null) putExtra("mode", mode); if (locked) putExtra("locked", true) })
        }
        val toolRows = listOf(
            arrayOf("chats", "ic_row_chat", "Chats", "Read and reply to your WhatsApp chats here"),
            arrayOf("favorites", "ic_row_bell", "Favorite chats", "Pick people, set a time window, get “online ආවා” alerts and see the history"),
            arrayOf("lastseen", "ic_row_seen", "Last Seen", "Live contact presence and online/offline history shared by WhatsApp"),
            arrayOf("locked", "ic_lock", "Locked chats", "Chats you locked in WhatsApp (opens with your phone lock)"),
            arrayOf("calls", "ic_row_call", "Calls", "Incoming calls your WhatsApp got (missed, answered, rejected)"),
            arrayOf("statuses", "ic_row_status", "Statuses", "Statuses your contacts posted in the last 24 hours"),
            arrayOf("deleted", "ic_delete", "Deleted messages", "Messages people deleted in your chats"),
            arrayOf("viewonce", "ic_row_once", "View once", "Photos, videos and voices sent as view once, kept when they arrive"),
            arrayOf("report", "ic_row_report", "Reports", "Daily and weekly summary of your chats and calls"),
            arrayOf("blocked", "ic_row_block", "Blocked contacts", "See who you blocked and unblock them"),
            arrayOf("meme", "ic_row_image", "Meme sticker", "Photo + your voice → a sticker with sound for WhatsApp"),
            arrayOf("replies", "ic_row_reply", "Busy mode & auto replies", "Your own answer when someone says “hi” or “what are you doing”"),
            arrayOf("schedule", "ic_row_clock", "Scheduled messages", "Send a message at a time you pick"),
            arrayOf("callrem", "ic_row_bell", "Call reminders", "Rings at the time and lets you call with one tap"),
            arrayOf("language", "ic_row_lang", "Language", "Which language your bot replies in on WhatsApp"),
            arrayOf("hideonline", "ic_row_hide", "Hide online from", "Chosen people never see you online, even while others do")
        ).filter { it[0] !in toolsOff && !(it[0] == "deleted" && "chats" in toolsOff) }
        val actions = mapOf<String, () -> Unit>(
            "chats" to go(ChatsActivity::class.java),
            "favorites" to go(FavoritesActivity::class.java),
            "lastseen" to go(LastSeenActivity::class.java),
            "locked" to go(ChatsActivity::class.java, locked = true),
            "calls" to go(BotCallsActivity::class.java),
            "statuses" to go(BotStatusActivity::class.java),
            "deleted" to go(BotDeletedActivity::class.java),
            "viewonce" to go(ViewOnceActivity::class.java),
            "report" to go(BotReportActivity::class.java),
            "blocked" to go(BlockedActivity::class.java),
            "meme" to go(MemeStickerActivity::class.java),
            "replies" to go(BotToolsActivity::class.java, "replies"),
            "schedule" to go(BotToolsActivity::class.java, "schedule"),
            "callrem" to go(CallRemindersActivity::class.java),
            "language" to go(LanguageActivity::class.java),
            "hideonline" to go(HideOnlineActivity::class.java)
        )
        if (toolRows.isNotEmpty()) {
            content.addView(section("Tools"))
            content.addView(card(0).apply {
                toolRows.forEachIndexed { idx, r ->
                    if (idx > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(60) })
                    addView(LinearLayout(this@BotActivity).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                        setPadding(px(16), px(13), px(12), px(13))
                        addView(android.widget.ImageView(this@BotActivity).apply {
                            setImageResource(resources.getIdentifier(r[1], "drawable", packageName))
                            setColorFilter(cText)
                        }, LinearLayout.LayoutParams(px(24), px(24)).apply { leftMargin = px(5); rightMargin = px(5) })
                        addView(LinearLayout(this@BotActivity).apply {
                            orientation = LinearLayout.VERTICAL
                            setPadding(px(10), 0, 0, 0)
                            addView(tv(r[2], 15f, cText, true))
                            addView(tv(r[3], 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
                        }, LinearLayout.LayoutParams(0, -2, 1f))
                        addView(tv("›", 20f, cSub).apply { setPadding(px(6), 0, px(4), 0) })
                        setOnClickListener { actions[r[0]]?.invoke() }
                    })
                }
            }, lp())
        }

        // automatic features
        content.addView(section("Automatic"))
        val autos = inf?.optJSONArray("auto") ?: fallbackAuto()
        content.addView(card(0).apply {
            for (i in 0 until autos.length()) {
                val t = autos.getJSONObject(i)
                if (i > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                addView(switchRow(t.optString("key"), t.optString("title"), t.optString("desc"), settings.optBoolean(t.optString("key")), null))
            }
        }, lp())

        // command groups
        content.addView(section("Commands"))
        val groups = inf?.optJSONArray("groups") ?: fallbackGroups()
        content.addView(card(0).apply {
            for (i in 0 until groups.length()) {
                val g = groups.getJSONObject(i)
                if (i > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                addView(switchRow(g.optString("key"), g.optString("title"), g.optString("desc"),
                    settings.optBoolean(g.optString("key"), true), g.optJSONArray("items")))
            }
        }, lp())

        // about
        content.addView(section("About"))
        val founder = inf?.optJSONObject("founder")
        content.addView(card().apply {
            fun line(k: String, v: String) = LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                setPadding(0, px(5), 0, px(5))
                addView(tv(k, 14f, cSub), LinearLayout.LayoutParams(0, -2, 1f))
                addView(tv(v, 14f, cText, true))
            }
            addView(line("Bot", inf?.optString("name")?.ifEmpty { null } ?: "VIDRO-MD"))
            addView(line("Version", inf?.optString("version")?.ifEmpty { null } ?: "-"))
            addView(line("Prefix", inf?.optString("prefix")?.ifEmpty { null } ?: "."))
            addView(line("Made by", credit))
            val fNum = founder?.optString("number") ?: ""
            if (fNum.isNotEmpty()) addView(btn("Contact $credit", 1) {
                try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$fNum"))) } catch (e: Exception) { toast("WhatsApp isn't installed") }
            }, lp(12))
        }, lp())

        content.addView(btn("Unlink bot", 2) { confirmUnlink() }, lp(22))
        startLoop()
    }

    /** One switch row. When [items] is given, tapping the row shows that group's commands under it. */
    private fun switchRow(key: String, title: String, desc: String, on: Boolean, items: JSONArray?): View {
        val sw = Switch(this).apply {
            isChecked = on
            thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
            trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
        }
        val cmdList = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(px(16), 0, px(16), px(12))
        }
        if (items != null) for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            cmdList.addView(LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                background = shape(cCard2, 10)
                setPadding(px(12), px(9), px(12), px(9))
                addView(tv(item.optString("cmd"), 14f, cWa, true).apply { typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD) })
                addView(tv(item.optString("desc"), 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
                setOnClickListener {
                    val c = item.optString("cmd").split(" ", "/").first { s -> s.isNotBlank() }
                    (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("cmd", c))
                    toast("$c copied")
                }
            }, lp(if (i == 0) 0 else 6))
        }
        fun dim(checked: Boolean) { cmdList.alpha = if (checked) 1f else 0.4f }
        dim(on)
        sw.setOnCheckedChangeListener { v, checked ->
            if (v.tag == "revert") { v.tag = null; dim(checked); return@setOnCheckedChangeListener }
            dim(checked)
            sendSetting(key, checked) { v.tag = "revert"; v.isChecked = !checked }
        }
        val arrow = tv("›", 20f, cSub).apply { setPadding(px(4), 0, px(10), 0) }
        val head = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(16), px(12), px(12), px(12))
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(tv(title, 15f, cText, true))
                if (desc.isNotEmpty()) addView(tv(desc, 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            if (items != null && items.length() > 0) addView(arrow)
            addView(sw)
            setOnClickListener {
                if (items != null && items.length() > 0) {
                    val open = cmdList.visibility != View.VISIBLE
                    cmdList.visibility = if (open) View.VISIBLE else View.GONE
                    arrow.animate().rotation(if (open) 90f else 0f).setDuration(150).start()
                } else sw.toggle()
            }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(head)
            addView(cmdList)
        }
    }

    private fun sendSetting(key: String, value: Boolean, revert: () -> Unit) {
        thread {
            val r = try { Bot.set(this, key, value) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r == null || !r.ok) {
                    revert()
                    toast(if (r == null) Err.NO_NET else r.message(Err.SERVER))
                }
            }
        }
    }

    // ---------- plans: 1 day free, then a bot key

    private fun keyInput() = EditText(this).apply {
        hint = "BOT-XXXX-XXXX"; textSize = 17f; setTextColor(cText); setHintTextColor(Color.parseColor("#636366"))
        gravity = Gravity.CENTER; isAllCaps = true
        typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        background = shape(cCard2, 12)
        setPadding(px(14), px(13), px(14), px(13))
    }

    private fun buyKey(number: String, plan: JSONObject? = null) {
        val fNum = info?.optJSONObject("founder")?.optString("number")?.ifEmpty { null } ?: "94703327225"
        val msg = if (plan == null) "Hi, I want a VIDRO-MD bot key for +$number"
            else "Hi, I want the VIDRO-MD ${plan.optString("name")} plan (${plan.optInt("days")} days" +
                (plan.optString("price").let { if (it.isNotEmpty()) ", $it" else "" }) + ") for +$number"
        try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$fNum?text=" + Uri.encode(msg)))) }
        catch (e: Exception) { toast("WhatsApp isn't installed") }
    }

    /** Sends a key to the server. [done] gets null when it worked, or the message to show. */
    private fun sendKey(number: String, key: String, done: (String?, Int) -> Unit) {
        if (key.filter { it.isLetterOrDigit() }.length < 8) { done("Enter the whole bot key.", 0); return }
        thread {
            val r = try { Bot.redeem(number, key.trim()) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> done(if (Err.online(this)) Err.SERVER else Err.NO_NET, 0)
                    !r.ok -> done(r.message(Err.SERVER), 0)
                    else -> { Bot.markKeyed(this, number); done(null, r.json.optInt("days")) }
                }
            }
        }
    }

    private fun showNeedKey(number: String, pairAfter: Boolean, forAdd: Boolean = false) {
        reset("needkey")
        stopLoop()
        content.addView(card(20).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(botIcon(64), LinearLayout.LayoutParams(px(64), px(64)))
            addView(tv(if (forAdd) "Unlock your 2nd number" else "Your free day has ended", 19f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) }, lp())
            addView(tv(if (forAdd) "A bot key is needed to add a second WhatsApp number. Buy a key below, then enter it here. The key's days are added to this number."
                else "Choose a plan below to keep using your WhatsApp bot, then enter the bot key you get. Your settings are kept.", 14f, cSub).apply {
                gravity = Gravity.CENTER; setPadding(0, px(6), 0, 0)
            }, lp())
            val input = keyInput()
            addView(input, lp(18))
            val err = tv("", 13f, cRed).apply { visibility = View.GONE; gravity = Gravity.CENTER; setPadding(0, px(8), 0, 0) }
            addView(err, lp())
            addView(btn("Activate key", 0) { b ->
                (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(input.windowToken, 0)
                b.isEnabled = false; b.text = "Checking…"; b.alpha = 0.7f
                sendKey(number, input.text.toString()) { e, days ->
                    b.isEnabled = true; b.text = "Activate key"; b.alpha = 1f
                    if (e != null) { err.text = e; err.visibility = View.VISIBLE; return@sendKey }
                    toast("Bot key added: $days days")
                    if (pairAfter) {
                        showLoading("Getting your code…")
                        requestCode(number) { m -> showNumber(m) }
                    } else { showLoading("Opening your bot…"); refresh() }
                }
            }, lp(14))
        }, lp(24))
        addPlans(number)
        content.addView(tv("+$number", 13f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) }, lp())
    }

    /** "Choose a plan": loads the plans and prices from the server. Buy opens WhatsApp with the plan filled in. */
    private fun addPlans(number: String) {
        content.addView(section("Choose a plan"))
        val box = card(0)
        box.addView(tv("Loading plans…", 13f, cSub).apply { setPadding(px(16), px(16), px(16), px(16)) })
        content.addView(box, lp())
        content.addView(tv("Tap Buy to message $credit on WhatsApp. You get a bot key to enter here.", 12f, cSub).apply {
            setPadding(px(6), px(10), px(6), 0)
        }, lp())
        thread {
            val r = try { Bot.offers() } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                box.removeAllViews()
                val list = r?.json?.optJSONArray("offers")
                if (list == null || list.length() == 0) {
                    box.addView(btn("Get a key on WhatsApp", 1) { buyKey(number) }.apply { }, lp())
                    return@runOnUiThread
                }
                for (i in 0 until list.length()) {
                    val o = list.getJSONObject(i)
                    if (i > 0) box.addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                    box.addView(LinearLayout(this).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                        setPadding(px(16), px(14), px(12), px(14))
                        addView(LinearLayout(this@BotActivity).apply {
                            orientation = LinearLayout.VERTICAL
                            addView(tv(o.optString("name"), 15f, cText, true))
                            addView(tv("${o.optInt("days")} days" + o.optString("price").let { if (it.isNotEmpty()) "  •  $it" else "" }, 13f, cWa, true).apply { setPadding(0, px(3), 0, 0) })
                        }, LinearLayout.LayoutParams(0, -2, 1f))
                        addView(btn("Buy", 0) { buyKey(number, o) }.apply { textSize = 13f; setPadding(px(18), px(9), px(18), px(9)) })
                    })
                }
            }
        }
    }

    /** New number: watch a few ads, then the bot is free for 1 day. */
    private fun showFreeDay(number: String, ads: Int) {
        reset("freeday")
        stopLoop()
        content.addView(card(20).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(botIcon(64), LinearLayout.LayoutParams(px(64), px(64)))
            addView(tv("Get your free day", 19f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) }, lp())
            addView(tv("Watch $ads short ads and use your WhatsApp bot free for 1 day.", 14f, cSub).apply {
                gravity = Gravity.CENTER; setPadding(0, px(6), 0, 0)
            }, lp())
            val err = tv("", 13f, cRed).apply { visibility = View.GONE; gravity = Gravity.CENTER; setPadding(0, px(10), 0, 0) }
            addView(err, lp())
            addView(btn("Watch $ads ads", 0) { b ->
                fun fail(m: String) { b.isEnabled = true; b.alpha = 1f; b.text = "Watch $ads ads"; err.text = m; err.visibility = View.VISIBLE }
                b.isEnabled = false; b.alpha = 0.7f; b.text = "Please wait…"; err.visibility = View.GONE
                thread {
                    val fi = FreeKey.status(applicationContext)
                    val st = try { Bot.trialStart(this@BotActivity, number) } catch (e: Exception) { null }
                    runOnUiThread {
                        if (!alive) return@runOnUiThread
                        when {
                            st == null -> fail(if (Err.online(this@BotActivity)) Err.SERVER else Err.NO_NET)
                            st.json.optString("error") == "need_key" -> showNeedKey(number, true)
                            !st.ok -> fail(st.message(Err.SERVER))
                            fi == null || fi.gameId.isBlank() -> fail("Ads are not available right now. Please try again in a moment.")
                            else -> FreeAds(this@BotActivity, FreeKey.Info(true, fi.ads, fi.gameId, fi.placement, fi.test, false, false, ""),
                                progress = { n, total -> b.text = if (n < total) "Watching ad ${n + 1} of $total…" else "Almost done…" },
                                finished = { ok, msg ->
                                    if (!ok) fail(if (msg.startsWith("Please watch")) "Please watch the whole ad to get your free day." else "Ads could not load. Please try again in a moment.")
                                    else {
                                        b.text = "Getting your free day…"
                                        thread {
                                            val c = try { Bot.trialClaim(this@BotActivity, number, fi.ads) } catch (e: Exception) { null }
                                            runOnUiThread {
                                                if (!alive) return@runOnUiThread
                                                when {
                                                    c == null -> fail(if (Err.online(this@BotActivity)) Err.SERVER else Err.NO_NET)
                                                    !c.ok -> fail(c.message(Err.SERVER))
                                                    else -> { toast("Free day unlocked"); showLoading("Getting your code…"); requestCode(number) { m -> showNumber(m) } }
                                                }
                                            }
                                        }
                                    }
                                }).begin()
                        }
                    }
                }
            }, lp(18))
        }, lp(24))

        // already has a key
        content.addView(section("Have a bot key?"))
        content.addView(card().apply {
            val input = keyInput()
            addView(input, lp())
            val err = tv("", 13f, cRed).apply { visibility = View.GONE; setPadding(0, px(8), 0, 0) }
            addView(err, lp())
            addView(btn("Activate key", 1) { b ->
                b.isEnabled = false; b.text = "Checking…"
                sendKey(number, input.text.toString()) { e, days ->
                    b.isEnabled = true; b.text = "Activate key"
                    if (e != null) { err.text = e; err.visibility = View.VISIBLE; return@sendKey }
                    toast("Bot key added: $days days")
                    showLoading("Getting your code…")
                    requestCode(number) { m -> showNumber(m) }
                }
            }, lp(12))
        }, lp())
        addPlans(number)
    }

    private fun planCard(plan: JSONObject?): View? {
        val type = plan?.optString("type") ?: return null
        val until = plan.optLong("until")
        val now = plan.optLong("now").takeIf { it > 0 } ?: System.currentTimeMillis()
        val (title, sub, color) = when (type) {
            "trial" -> {
                val m = ((until - now) / 60000).coerceAtLeast(0)
                Triple("Free trial", "%dh %02dm left".format(m / 60, m % 60), cOrange)
            }
            "paid" -> Triple("Bot key active", "Until " + java.text.SimpleDateFormat("d MMM yyyy", java.util.Locale.ENGLISH).format(java.util.Date(until)), cWa)
            "free" -> Triple("Free forever", "No key needed", cWa)
            else -> return null
        }
        return card(14).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(LinearLayout(this@BotActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(tv("●  $title", 14f, color, true))
                addView(tv(sub, 13f, cSub).apply { setPadding(0, px(3), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            if (type != "free") addView(btn(if (type == "trial") "Get key" else "Add key", 1) { addKeyDialog() }.apply {
                textSize = 13f; setPadding(px(14), px(9), px(14), px(9))
            })
        }
    }

    private fun addKeyDialog() {
        val number = Bot.number(this)
        val input = keyInput()
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(20), px(8), px(20), 0)
            addView(input, lp())
        }
        AlertDialog.Builder(this)
            .setTitle("Add a bot key")
            .setMessage("The key's days are added to your bot.")
            .setView(box)
            .setNeutralButton("Get a key") { _, _ -> buyKey(number) }
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Activate") { _, _ ->
                sendKey(number, input.text.toString()) { e, days ->
                    if (e != null) toast(e) else { toast("Bot key added: $days days"); showLoading("Opening your bot…"); refresh() }
                }
            }
            .show()
    }

    // ---------- two numbers

    private fun waSwitch(on: Boolean) = Switch(this).apply {
        isChecked = on
        thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
        trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cWa, Color.parseColor("#3A3A3C")))
    }

    /** Forgets the active number. When the 2nd number is still linked the bot opens on it, otherwise back to link screen. */
    private fun dropActive(note: String?, toNumber: Boolean = false) {
        Bot.clear(this)
        if (Bot.linked(this)) {
            if (note != null) toast(note)
            showLoading("Opening your bot…"); refresh()
        } else if (toNumber || note != null) showNumber(note) else showWelcome()
    }

    private fun startAddNumber() {
        if (!Bot.canAddNumber(this)) { toast("You can link up to ${Bot.MAX_NUMBERS} numbers"); return }
        stopLoop()
        adding = true
        showNumber(null)
    }

    private fun cancelAdd() {
        adding = false
        showLoading("Opening your bot…"); refresh()
    }

    /** "WhatsApp numbers": each linked number is a switch (the one that is on is the bot you are using).
     *  The empty slot is locked: Add -> number -> bot key (buy / enter) -> code. */
    private fun addNumbersCard() {
        val cur = Bot.number(this)
        val list = Bot.accounts(this).filter { it.confirmed || it.number == cur }
        content.addView(section("WhatsApp numbers"))
        content.addView(card(0).apply {
            list.forEachIndexed { i, a ->
                if (i > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                val active = a.number == cur
                val sw = waSwitch(active)
                sw.setOnCheckedChangeListener { v, checked ->
                    if (v.tag == "revert") { v.tag = null; return@setOnCheckedChangeListener }
                    if (active || !checked) {
                        v.tag = "revert"; v.isChecked = active
                        if (active) toast("Switch on your other number to change")
                        return@setOnCheckedChangeListener
                    }
                    if (Bot.switchTo(this@BotActivity, a.number)) {
                        toast("Now using +${a.number}")
                        stopLoop(); showLoading("Opening your bot…"); refresh()
                    } else { v.tag = "revert"; v.isChecked = false; toast(Err.TRY) }
                }
                addView(LinearLayout(this@BotActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(16), px(12), px(12), px(12))
                    addView(LinearLayout(this@BotActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        addView(tv("+" + a.number, 15f, cText, true))
                        addView(tv(if (active) "Number ${i + 1} • in use" else "Number ${i + 1} • switch on to use", 12f, if (active) cWa else cSub).apply { setPadding(0, px(2), 0, 0) })
                    }, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(sw)
                    setOnClickListener { sw.toggle() }
                })
            }
            if (list.size < Bot.MAX_NUMBERS) {
                if (list.isNotEmpty()) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                addView(LinearLayout(this@BotActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(16), px(12), px(12), px(12))
                    addView(ImageView(this@BotActivity).apply {
                        setImageResource(R.drawable.ic_lock); setColorFilter(cSub)
                    }, LinearLayout.LayoutParams(px(22), px(22)).apply { rightMargin = px(12) })
                    addView(LinearLayout(this@BotActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        addView(tv("Add another number", 15f, cText, true))
                        addView(tv("Number ${list.size + 1} • needs a bot key", 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
                    }, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(btn("Add", 1) { startAddNumber() }.apply { textSize = 13f; setPadding(px(16), px(9), px(16), px(9)) })
                    setOnClickListener { startAddNumber() }
                })
            }
        }, lp())
    }

    private fun confirmUnlink() {
        AlertDialog.Builder(this)
            .setTitle("Unlink +${Bot.number(this)}?")
            .setMessage("The bot stops and is removed from your WhatsApp linked devices." +
                if (Bot.accounts(this).size > 1) " Your other number stays linked." else "")
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Unlink") { _, _ ->
                stopLoop()
                showLoading("Unlinking…")
                thread {
                    val r = try { Bot.logout(this) } catch (e: Exception) { null }
                    runOnUiThread {
                        if (!alive) return@runOnUiThread
                        if (r == null) { toast(Err.NO_NET); showLoading("Checking your bot…"); refresh() }
                        else { toast("Bot unlinked"); dropActive(null) }
                    }
                }
            }
            .show()
    }

    // used only when the server's /api/info can't be read
    private fun fallbackAuto(): JSONArray = JSONArray().apply {
        listOf(
            Triple("autostatus", "Auto status view", "Views statuses automatically"),
            Triple("statusreact", "Status react", "Reacts to statuses with a heart"),
            Triple("autosavestatus", "Auto save status", "Saves every status to your own chat"),
            Triple("statussend", "Send status on reply", "Sends your status to anyone who replies “send”"),
            Triple("autoread", "Auto read", "Marks messages as read"),
            Triple("autoreact", "Auto react", "Reacts to messages with a random emoji"),
            Triple("autotyping", "Auto typing", "Shows “typing…” when a command runs"),
            Triple("autorecording", "Auto recording", "Shows “recording…” when a command runs"),
            Triple("anticall", "Anti call", "Rejects incoming calls"),
            Triple("autobio", "Auto bio", "Updates your about with the bot uptime"),
            Triple("antidelete", "Anti delete", "When someone deletes a message for everyone, it is sent to your own chat")
        ).forEach { (k, t, d) -> put(JSONObject().put("key", k).put("title", t).put("desc", d)) }
    }

    private fun fallbackGroups(): JSONArray = JSONArray().apply {
        listOf(
            Triple("status", "Status saver", "Save statuses by replying “save”"),
            Triple("download", "Downloads", "Songs and videos from YouTube"),
            Triple("sticker", "Stickers", "Make and edit stickers"),
            Triple("image", "Photo tools", "HD and effects for photos"),
            Triple("tools", "Tools", "Voice, translate, weather and more"),
            Triple("games", "Games", "Tic-tac-toe, quiz, truth or dare"),
            Triple("group", "Group tools", "Admin tools for groups")
        ).forEach { (k, t, d) -> put(JSONObject().put("key", k).put("title", t).put("desc", d)) }
    }
}
