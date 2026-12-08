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
 * Settings → Bots → Telegram Bot.
 * welcome animation → paste BotFather token → claim ownership (tap Start in Telegram) → dashboard.
 * Telegram bots use the official Bot API, so there is no ban risk.
 */
class TelegramBotActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#000000")
    private val cCard = Color.parseColor("#1C1C1E")
    private val cCard2 = Color.parseColor("#2C2C2E")
    private val cLine = Color.parseColor("#2C2C2E")
    private val cText = Color.parseColor("#FFFFFF")
    private val cSub = Color.parseColor("#8E8E93")
    private val cTg = Color.parseColor("#2AABEE")
    private val cTgDark = Color.parseColor("#0E2A3D")
    private val cTgSoft = Color.parseColor("#B9E3F8")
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
    private var alive = true
    private var pill: TextView? = null
    private var uptimeText: TextView? = null
    private val statViews = HashMap<String, TextView>()
    private var bcastLine: TextView? = null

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

    /** kind: 0 = blue, 1 = grey, 2 = red */
    private fun btn(t: String, kind: Int, onClick: (TextView) -> Unit): TextView {
        val fill = when (kind) { 0 -> cTg; 2 -> Color.parseColor("#3A1714"); else -> cCard2 }
        val fg = when (kind) { 2 -> cRed; else -> cText }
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
        background = oval(cTg)
        addView(ImageView(this@TelegramBotActivity).apply {
            setImageResource(R.drawable.ic_wa_bot)
            setColorFilter(Color.WHITE)
        }, FrameLayout.LayoutParams(px(size * 55 / 100), px(size * 55 / 100), Gravity.CENTER))
    }

    private fun keep(a: Animator): Animator { running.add(a); return a }

    private fun openUrl(url: String) {
        try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } catch (e: Exception) { toast("No app can open this link") }
    }

    // ------------------------------------------------------------------ lifecycle

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(16), px(4), px(16), px(28)) }
        scroll = ScrollView(this).apply { addView(content, FrameLayout.LayoutParams(-1, -2)) }
        stage = FrameLayout(this).apply { visibility = View.GONE }
        topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(12), px(14), px(8))
            addView(tv("‹", 30f, cText, true).apply { setPadding(px(8), 0, px(14), px(4)); setOnClickListener { finish() } })
            addView(tv("Telegram Bot", 20f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
        }
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(cBg)
            addView(LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(topBar, LinearLayout.LayoutParams(-1, -2))
                addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
            }, FrameLayout.LayoutParams(-1, -1))
            addView(stage, FrameLayout.LayoutParams(-1, -1))
        })

        when {
            !Bot.configured() -> showMessage("Bot server not set",
                "Add the bot server address in Bot.kt (Bot.SERVER) and build the app again.", null, null)
            Bot.tgLinked(this) -> { showLoading("Checking your bot…"); refresh() }
            else -> { showWelcome(); loadInfo() }
        }
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.check(this)
        License.watch(this)
        if (screen == "claim" || screen == "dash") { startLoop(); if (screen == "claim") refresh() }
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
        if (screen == "token") { showWelcome(); return }
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }

    private fun stopAnims() { running.forEach { it.cancel() }; running.clear() }

    private fun startLoop() {
        stopLoop()
        val r = object : Runnable {
            var n = 0
            override fun run() {
                if (!alive) return
                when (screen) {
                    "claim" -> if (n % 3 == 0) refresh()
                    "dash" -> if (n > 0 && n % 10 == 0) refresh()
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

    private fun tgInfo(): JSONObject? = info?.optJSONObject("telegram")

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
            val r = try { Bot.tgStatus(this) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r == null) {
                    if (screen == "loading") showMessage("Can't reach the bot server", "Check your internet and try again.", "Try again") {
                        showLoading("Checking your bot…"); refresh()
                    } else if (pill != null) setPill("Server unreachable", cSub)
                    return@runOnUiThread
                }
                if (r.code == 401) { Bot.tgClear(this); showToken("Your bot was disconnected. Connect it again."); return@runOnUiThread }
                val j = r.json
                when (j.optString("status")) {
                    "disabled" -> showMessage("Bot turned off",
                        "The Vidro team turned off this bot. Contact $credit if you think this is a mistake.", null, null)
                    "invalid" -> showMessage("Bot token stopped working",
                        "Telegram no longer accepts this bot's token (it may have been revoked in @BotFather). Connect it again with a new token.", "Connect again") {
                        Bot.tgClear(this); showToken(null)
                    }
                    else -> {
                        val needsOwner = j.isNull("owner") && !j.isNull("claimLink")
                        when {
                            needsOwner && screen != "claim" -> showClaim(j)
                            needsOwner -> {}
                            screen == "dash" -> updateDash(j)
                            else -> { if (screen == "claim") toast("You're the owner now"); showDash(j) }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ screens

    private fun reset(name: String) {
        screen = name
        pill = null; uptimeText = null; bcastLine = null
        statViews.clear()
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
            addView(ProgressBar(this@TelegramBotActivity).apply { indeterminateTintList = ColorStateList.valueOf(cTg) }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(tv(t, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) })
        }, lp())
    }

    private fun showMessage(title: String, msg: String, action: String?, onAction: (() -> Unit)?) {
        reset("message")
        content.addView(card(20).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(botIcon(64), LinearLayout.LayoutParams(px(64), px(64)))
            addView(tv(title, 18f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(14), 0, 0) }, lp())
            addView(tv(msg, 14f, cSub).apply { gravity = Gravity.CENTER; setPadding(0, px(6), 0, 0) }, lp())
            if (action != null && onAction != null) addView(btn(action, 0) { onAction() }, lp(18))
        }, lp(40))
    }

    // ---------- 0) welcome animation

    private fun showWelcome() {
        reset("welcome")
        topBar.visibility = View.GONE
        stage.visibility = View.VISIBLE
        val w = resources.displayMetrics.widthPixels
        val h = resources.displayMetrics.heightPixels

        // little paper planes and emoji drifting across the screen
        val bits = listOf("✈️", "🎵", "🎮", "💬", "🖼️", "⚡", "🌐", "✨")
        for (i in 0 until 14) {
            val chip = tv(bits[i % bits.size], 15f + Random.nextInt(10), cText).apply {
                gravity = Gravity.CENTER
                background = oval(Color.parseColor("#142AABEE"))
                alpha = 0f
            }
            val size = px(36 + Random.nextInt(22))
            stage.addView(chip, FrameLayout.LayoutParams(size, size).apply {
                leftMargin = -size; topMargin = Random.nextInt((h - size).coerceAtLeast(1))
            })
            keep(ObjectAnimator.ofPropertyValuesHolder(chip,
                PropertyValuesHolder.ofFloat(View.TRANSLATION_X, 0f, (w + size * 2).toFloat()),
                PropertyValuesHolder.ofFloat(View.TRANSLATION_Y, 0f, -px(60 + Random.nextInt(120)).toFloat()),
                PropertyValuesHolder.ofFloat(View.ALPHA, 0f, 0.9f, 0.9f, 0f)
            ).apply {
                duration = 5000L + Random.nextInt(3500)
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
        val logoBox = FrameLayout(this)
        for (i in 0 until 3) {
            val ring = View(this).apply { background = oval(Color.TRANSPARENT, cTg); alpha = 0f }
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
        // the logo flies in from the left like a paper plane
        val logo = botIcon(110).apply { translationX = -w.toFloat(); rotation = -30f; scaleX = 0.6f; scaleY = 0.6f }
        logoBox.addView(logo, FrameLayout.LayoutParams(px(110), px(110), Gravity.CENTER))
        center.addView(logoBox, LinearLayout.LayoutParams(px(240), px(240)))
        keep(ObjectAnimator.ofPropertyValuesHolder(logo,
            PropertyValuesHolder.ofFloat(View.TRANSLATION_X, -w.toFloat(), 0f),
            PropertyValuesHolder.ofFloat(View.ROTATION, -30f, 0f),
            PropertyValuesHolder.ofFloat(View.SCALE_X, 0.6f, 1f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 0.6f, 1f)
        ).apply { duration = 900; startDelay = 150; interpolator = OvershootInterpolator(1.6f); start() })
        keep(ObjectAnimator.ofFloat(logo, View.TRANSLATION_Y, 0f, -px(8).toFloat(), 0f).apply {
            duration = 2600; startDelay = 1100; repeatCount = ValueAnimator.INFINITE
            interpolator = AccelerateDecelerateInterpolator(); start()
        })

        val fullTitle = "Telegram Bot"
        val title = tv("", 30f, cText, true).apply { gravity = Gravity.CENTER }
        center.addView(title, LinearLayout.LayoutParams(-1, -2).apply { topMargin = -px(30) })
        keep(ValueAnimator.ofInt(0, fullTitle.length).apply {
            duration = 700; startDelay = 900
            addUpdateListener { title.text = fullTitle.substring(0, it.animatedValue as Int) }
            start()
        })

        val sub = tv("Your own Telegram bot, run by Vidro", 14f, cTgSoft).apply {
            gravity = Gravity.CENTER; alpha = 0f; translationY = px(14).toFloat()
        }
        center.addView(sub, lp(8))
        sub.animate().alpha(1f).translationY(0f).setStartDelay(1600).setDuration(500).start()

        val made = tv("MADE BY $credit", 12f, cTg, true).apply {
            gravity = Gravity.CENTER
            background = shape(Color.parseColor("#1A2AABEE"), 20, Color.parseColor("#552AABEE"))
            setPadding(px(16), px(7), px(16), px(7))
            alpha = 0f
            letterSpacing = 0.9f
        }
        center.addView(made, lp(18, -2))
        keep(ValueAnimator.ofFloat(0.9f, 0.18f).apply {
            duration = 900; startDelay = 2000
            interpolator = DecelerateInterpolator()
            addUpdateListener {
                made.letterSpacing = it.animatedValue as Float
                made.alpha = (1f - (made.letterSpacing - 0.18f) / 0.72f).coerceIn(0f, 1f)
            }
            start()
        })
        keep(ObjectAnimator.ofPropertyValuesHolder(made,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 1f, 1.06f, 1f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 1f, 1.06f, 1f)
        ).apply { duration = 1800; startDelay = 3000; repeatCount = ValueAnimator.INFINITE; start() })

        stage.addView(center, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER).apply { bottomMargin = px(70) })

        val go = btn("Continue", 0) { showToken(null) }.apply { alpha = 0f; translationY = px(60).toFloat() }
        stage.addView(go, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            leftMargin = px(22); rightMargin = px(22); bottomMargin = px(34)
        })
        go.animate().alpha(1f).translationY(0f).setStartDelay(2700).setDuration(600)
            .setInterpolator(OvershootInterpolator(1.4f)).start()

        stage.addView(tv("✕", 18f, cSub, true).apply { gravity = Gravity.CENTER; setOnClickListener { finish() } },
            FrameLayout.LayoutParams(px(44), px(44), Gravity.TOP or Gravity.END).apply { topMargin = px(10); rightMargin = px(8) })
    }

    // ---------- 1) token

    private fun showToken(note: String?) {
        reset("token")
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(cTgDark, cCard)).apply { cornerRadius = px(20).toFloat() }
            setPadding(px(16), px(16), px(16), px(16))
            addView(botIcon(52), LinearLayout.LayoutParams(px(52), px(52)))
            addView(LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(14), 0, 0, 0)
                addView(tv("Connect your bot", 18f, cText, true))
                addView(tv("Step 1 of 2 • Get a token from BotFather", 13f, cTgSoft).apply { setPadding(0, px(3), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }, lp(6))

        content.addView(section("Make a bot in Telegram"))
        val steps = listOf(
            "Open @BotFather in Telegram",
            "Send /newbot, then pick a name and a username ending in “bot”",
            "BotFather sends you a token. Copy it.",
            "Come back here and paste it below."
        )
        content.addView(card(14).apply {
            steps.forEachIndexed { i, s ->
                addView(LinearLayout(this@TelegramBotActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(0, if (i == 0) 0 else px(12), 0, 0)
                    addView(tv("${i + 1}", 13f, Color.WHITE, true).apply { gravity = Gravity.CENTER; background = oval(cTg) },
                        LinearLayout.LayoutParams(px(24), px(24)))
                    addView(tv(s, 14f, cText).apply { setPadding(px(12), 0, 0, 0) }, LinearLayout.LayoutParams(0, -2, 1f))
                })
            }
            addView(btn("Open BotFather", 1) { openUrl("https://t.me/BotFather") }, lp(14))
        }, lp())

        val field = EditText(this).apply {
            hint = "123456789:AAH…"
            textSize = 14f; setTextColor(cText); setHintTextColor(Color.parseColor("#636366"))
            typeface = Typeface.MONOSPACE
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
            background = shape(cCard2, 12)
            setPadding(px(14), px(13), px(14), px(13))
        }
        val err = tv("", 13f, cRed).apply { visibility = View.GONE; setPadding(px(2), px(10), 0, 0) }
        if (note != null) { err.text = note; err.setTextColor(cOrange); err.visibility = View.VISIBLE }

        content.addView(section("Bot token"))
        content.addView(card().apply {
            addView(LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(field, LinearLayout.LayoutParams(0, -2, 1f))
                addView(tv("Paste", 14f, cTg, true).apply {
                    setPadding(px(14), px(12), px(4), px(12))
                    setOnClickListener {
                        val clip = (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).primaryClip
                        val t = clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this@TelegramBotActivity)?.toString()?.trim()
                        if (t.isNullOrEmpty()) toast("Nothing to paste") else field.setText(t)
                    }
                })
            })
            addView(err, lp())
            addView(btn("Connect bot", 0) { b ->
                val token = field.text.toString().trim()
                if (!Regex("^\\d{5,}:[A-Za-z0-9_-]{30,}$").matches(token)) {
                    err.text = "That doesn't look like a bot token. Copy the whole token from @BotFather."
                    err.setTextColor(cRed); err.visibility = View.VISIBLE
                    return@btn
                }
                (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(field.windowToken, 0)
                err.visibility = View.GONE
                b.isEnabled = false; b.text = "Connecting…"; b.alpha = 0.7f
                connect(token) { msg ->
                    b.isEnabled = true; b.text = "Connect bot"; b.alpha = 1f
                    err.text = msg; err.setTextColor(cRed); err.visibility = View.VISIBLE
                }
            }, lp(14))
        }, lp())

        content.addView(tv("Your token is kept on the Vidro bot server so it can run your bot. Anyone with the token can control the bot, so don't share it.", 12f, cSub).apply {
            setPadding(px(6), px(12), px(6), 0); setLineSpacing(px(2).toFloat(), 1f)
        }, lp())
        content.addView(tv("Made by $credit", 12f, Color.parseColor("#636366"), true).apply {
            gravity = Gravity.CENTER; setPadding(0, px(22), 0, 0)
        }, lp())
    }

    private fun connect(token: String, onError: (String) -> Unit) {
        thread {
            val r = try { Bot.tgLink(token) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                when {
                    r == null -> onError("Can't reach the bot server. Check your internet.")
                    !r.ok -> onError(r.message("Something went wrong (${r.code}). Try again."))
                    else -> {
                        val j = r.json
                        Bot.tgSave(this, j.optString("id"), j.optString("token"), j.optString("username"))
                        showClaim(JSONObject().put("username", j.optString("username")).put("name", j.optString("name")).put("claimLink", j.optString("claimLink")))
                    }
                }
            }
        }
    }

    // ---------- 2) claim ownership

    private fun showClaim(j: JSONObject) {
        reset("claim")
        val user = j.optString("username").ifEmpty { Bot.tgUsername(this) }
        val link = j.optString("claimLink")
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, px(10), 0, 0)
            addView(botIcon(64).apply { scaleX = 0.6f; scaleY = 0.6f; animate().scaleX(1f).scaleY(1f).setDuration(450).setInterpolator(OvershootInterpolator(2f)).start() },
                LinearLayout.LayoutParams(px(64), px(64)))
            addView(tv(j.optString("name").ifEmpty { "Your bot" } + " is connected", 19f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(12), 0, 0) })
            addView(tv("Step 2 of 2 • Make yourself the owner", 13f, cSub).apply { setPadding(0, px(4), 0, 0) })
        }, lp())

        content.addView(card(18).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            addView(tv("@$user", 22f, cTg, true).apply { gravity = Gravity.CENTER })
            addView(tv("Open your bot and tap Start. Whoever taps Start from this link becomes the owner.", 13f, cSub).apply {
                gravity = Gravity.CENTER; setPadding(0, px(8), 0, 0)
            })
            addView(btn("Open @$user", 0) { openUrl(link.ifEmpty { "https://t.me/$user" }) }, lp(16))
        }, lp(18))

        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            addView(ProgressBar(this@TelegramBotActivity).apply { indeterminateTintList = ColorStateList.valueOf(cTg) }, LinearLayout.LayoutParams(px(16), px(16)))
            addView(tv("Waiting for you to tap Start…", 13f, cSub, true), LinearLayout.LayoutParams(-2, -2).apply { leftMargin = px(8) })
        }, lp(18))

        content.addView(tv("Cancel", 15f, cSub, true).apply {
            gravity = Gravity.CENTER
            setPadding(0, px(18), 0, px(6))
            setOnClickListener { confirmRemove() }
        }, lp(10))
        startLoop()
    }

    // ---------- 3) dashboard

    private fun setPill(t: String, color: Int) {
        pill?.apply {
            text = "●  $t"
            setTextColor(color)
            background = shape(Color.argb(40, Color.red(color), Color.green(color), Color.blue(color)), 20)
        }
    }

    private fun updateDash(j: JSONObject) {
        when (j.optString("status")) {
            "connected" -> setPill("Online", cTg)
            "reconnecting", "starting" -> setPill("Reconnecting", cOrange)
            else -> setPill("Offline", cSub)
        }
        uptimeText?.text = if (j.optString("uptime").isNotEmpty()) "Uptime  " + j.optString("uptime") else ""
        j.optJSONObject("stats")?.let { st -> statViews.forEach { (k, v) -> v.text = st.optInt(k).toString() } }
        bcastLine?.let { line ->
            val b = j.optJSONObject("broadcast")
            if (b == null) { line.visibility = View.GONE } else {
                line.visibility = View.VISIBLE
                line.text = if (b.optBoolean("running")) "Sending\u2026 ${b.optInt("sent")}/${b.optInt("total")}"
                    else "Last broadcast: sent to ${b.optInt("sent")} of ${b.optInt("total")}" + (if (b.optInt("failed") > 0) " (${b.optInt("failed")} couldn't be reached)" else "")
            }
        }
    }

    private fun statTile(key: String, label: String): View {
        val num = tv("-", 22f, cText, true)
        statViews[key] = num
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(cCard, 14)
            setPadding(px(14), px(12), px(14), px(12))
            addView(tv(label, 12f, cSub))
            addView(num, lp(2))
        }
    }

    private fun multiField(hintText: String, value: String, lines: Int) = EditText(this).apply {
        hint = hintText; setText(value)
        textSize = 14f; setTextColor(cText); setHintTextColor(Color.parseColor("#636366"))
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
        minLines = lines; gravity = Gravity.TOP or Gravity.START
        background = shape(cCard2, 12)
        setPadding(px(14), px(12), px(14), px(12))
    }

    private fun showDash(j: JSONObject) {
        reset("dash")
        val settings = j.optJSONObject("settings") ?: JSONObject()
        val user = j.optString("username").ifEmpty { Bot.tgUsername(this) }

        val pillView = tv("", 12f, cTg, true).apply { setPadding(px(10), px(4), px(10), px(4)) }
        val upView = tv("", 12f, cSub).apply { setPadding(0, px(6), 0, 0) }
        pill = pillView
        uptimeText = upView
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(cTgDark, cCard)).apply { cornerRadius = px(22).toFloat() }
            setPadding(px(16), px(18), px(16), px(18))
            addView(botIcon(56), LinearLayout.LayoutParams(px(56), px(56)))
            addView(LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(14), 0, 0, 0)
                addView(tv(j.optString("name").ifEmpty { "Your bot" }, 18f, cText, true).apply { maxLines = 1 })
                addView(tv("@$user", 13f, cTgSoft).apply { setPadding(0, px(2), 0, 0) })
                if (!j.isNull("owner")) addView(tv("Owner: " + j.optString("owner"), 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
                addView(pillView, lp(8, -2))
                addView(upView)
            }, LinearLayout.LayoutParams(0, -2, 1f))
        }, lp(6))
        updateDash(j)

        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(btn("Open bot", 0) { openUrl("https://t.me/$user") }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(btn("Add to group", 1) { openUrl("https://t.me/$user?startgroup=true") }, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = px(10) })
        }, lp(12))

        content.addView(tv("Send /menu to your bot to see every command. Make it an admin in your groups to use the group tools. Anything you turn off here is blocked in Telegram too.", 12f, cSub).apply {
            setPadding(px(6), px(10), px(6), 0); setLineSpacing(px(2).toFloat(), 1f)
        }, lp())

        content.addView(section("Stats"))
        listOf(listOf("users" to "Users", "groups" to "Groups"), listOf("commands" to "Commands run", "downloads" to "Downloads")).forEachIndexed { r, row ->
            content.addView(LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                row.forEachIndexed { i, (k, label) ->
                    addView(statTile(k, label), LinearLayout.LayoutParams(0, -2, 1f).apply { if (i == 1) leftMargin = px(10) })
                }
            }, lp(if (r == 0) 0 else 10))
        }

        // inline search needs inline mode switched on in BotFather
        if (settings.optBoolean("inline") && !j.optBoolean("inlineEnabled")) {
            content.addView(card(14).apply {
                background = shape(Color.parseColor("#1A2AABEE"), 16, Color.parseColor("#552AABEE"))
                addView(tv("Turn on inline mode", 15f, cText, true))
                addView(tv("To search from any chat with @$user, open @BotFather, send /setinline, pick your bot and type a short hint like \u201CSearch songs\u2026\u201D.", 13f, cSub).apply { setPadding(0, px(4), 0, 0) })
                addView(btn("Open BotFather", 1) { openUrl("https://t.me/BotFather") }, lp(12))
            }, lp(14))
        }

        content.addView(section("Automatic"))
        val autos = tgInfo()?.optJSONArray("auto") ?: fallbackAuto()
        content.addView(card(0).apply {
            for (i in 0 until autos.length()) {
                val t = autos.getJSONObject(i)
                if (i > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                addView(switchRow(t.optString("key"), t.optString("title"), t.optString("desc"), settings.optBoolean(t.optString("key")), null))
            }
        }, lp())

        content.addView(section("Commands"))
        val groups = tgInfo()?.optJSONArray("groups") ?: fallbackGroups()
        content.addView(card(0).apply {
            for (i in 0 until groups.length()) {
                val g = groups.getJSONObject(i)
                if (i > 0) addView(divider(), LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(16) })
                addView(switchRow(g.optString("key"), g.optString("title"), g.optString("desc"),
                    settings.optBoolean(g.optString("key"), true), g.optJSONArray("items")))
            }
        }, lp())

        // welcome & rules
        val texts = j.optJSONObject("texts") ?: JSONObject()
        content.addView(section("Welcome and rules"))
        val welcomeField = multiField("Welcome to {group}, {name}!", texts.optString("welcome"), 2)
        val rulesField = multiField("Group rules (leave empty for none)", texts.optString("rules"), 3)
        content.addView(card().apply {
            addView(tv("Welcome message", 13f, cSub, true))
            addView(welcomeField, lp(6))
            addView(tv("{name} = the new member, {group} = the group name. Admins can set a different one per group with /setwelcome.", 11f, cSub).apply { setPadding(px(2), px(6), 0, 0) })
            addView(tv("Rules", 13f, cSub, true).apply { setPadding(0, px(14), 0, 0) })
            addView(rulesField, lp(6))
            addView(btn("Save", 0) { b ->
                b.isEnabled = false; b.alpha = 0.7f
                val w = welcomeField.text.toString().trim()
                val ru = rulesField.text.toString().trim()
                thread {
                    val r = try { Bot.tgTexts(this@TelegramBotActivity, w, ru) } catch (e: Exception) { null }
                    runOnUiThread {
                        if (!alive) return@runOnUiThread
                        b.isEnabled = true; b.alpha = 1f
                        toast(if (r?.ok == true) "Saved" else r?.message("Couldn't save") ?: "No connection")
                    }
                }
            }, lp(14))
        }, lp())

        // broadcast
        content.addView(section("Broadcast"))
        val bText = multiField("Write a message for everyone who uses your bot", "", 3)
        var target = "all"
        val targets = listOf("all" to "Everyone", "users" to "Users", "groups" to "Groups")
        val targetViews = targets.map { (_, label) -> tv(label, 13f, cSub, true) }
        fun paint() {
            targets.forEachIndexed { i, (k, _) ->
                val on = k == target
                targetViews[i].background = shape(if (on) cTg else Color.TRANSPARENT, 10)
                targetViews[i].setTextColor(if (on) Color.WHITE else cSub)
            }
        }
        paint()
        val bLine = tv("", 12f, cSub).apply { visibility = View.GONE; setPadding(px(2), px(10), 0, 0) }
        bcastLine = bLine
        content.addView(card().apply {
            addView(bText)
            addView(LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                background = shape(cCard2, 12)
                setPadding(px(3), px(3), px(3), px(3))
                targets.forEachIndexed { i, (k, _) ->
                    targetViews[i].gravity = Gravity.CENTER
                    targetViews[i].setPadding(0, px(9), 0, px(9))
                    targetViews[i].setOnClickListener { target = k; paint() }
                    addView(targetViews[i], LinearLayout.LayoutParams(0, -2, 1f))
                }
            }, lp(10))
            addView(bLine)
            addView(btn("Send broadcast", 0) { b ->
                val msgText = bText.text.toString().trim()
                if (msgText.isEmpty()) { toast("Write a message first"); return@btn }
                val who = targets.first { it.first == target }.second.lowercase()
                AlertDialog.Builder(this@TelegramBotActivity)
                    .setTitle("Send to $who?")
                    .setMessage("Your bot sends this message to every chat in \u201C$who\u201D. It can't be undone.")
                    .setNegativeButton("Cancel", null)
                    .setPositiveButton("Send") { _, _ ->
                        b.isEnabled = false; b.alpha = 0.7f
                        thread {
                            val r = try { Bot.tgBroadcast(this@TelegramBotActivity, msgText, target) } catch (e: Exception) { null }
                            runOnUiThread {
                                if (!alive) return@runOnUiThread
                                b.isEnabled = true; b.alpha = 1f
                                if (r?.ok == true) {
                                    bText.setText("")
                                    val bc = r.json.optJSONObject("broadcast")
                                    bLine.visibility = View.VISIBLE
                                    bLine.text = "Sending\u2026 0/${bc?.optInt("total") ?: 0}"
                                    toast("Broadcast started")
                                } else toast(r?.message("Couldn't send") ?: "No connection")
                            }
                        }
                    }
                    .show()
            }, lp(14))
        }, lp())

        content.addView(section("About"))
        val founder = info?.optJSONObject("founder")
        content.addView(card().apply {
            fun line(k: String, v: String) = LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                setPadding(0, px(5), 0, px(5))
                addView(tv(k, 14f, cSub), LinearLayout.LayoutParams(0, -2, 1f))
                addView(tv(v, 14f, cText, true))
            }
            addView(line("Engine", info?.optString("name")?.ifEmpty { null } ?: "VIDRO-MD"))
            addView(line("Version", info?.optString("version")?.ifEmpty { null } ?: "-"))
            addView(line("Platform", "Telegram Bot API"))
            addView(line("Made by", credit))
            val fNum = founder?.optString("number") ?: ""
            if (fNum.isNotEmpty()) addView(btn("Contact $credit", 1) { openUrl("https://wa.me/$fNum") }, lp(12))
        }, lp())

        content.addView(btn("Remove bot", 2) { confirmRemove() }, lp(22))
        startLoop()
    }

    private fun switchRow(key: String, title: String, desc: String, on: Boolean, items: JSONArray?): View {
        val sw = Switch(this).apply {
            isChecked = on
            thumbTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(Color.WHITE, Color.parseColor("#D1D1D6")))
            trackTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(cTg, Color.parseColor("#3A3A3C")))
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
                addView(tv(item.optString("cmd"), 14f, cTg, true).apply { typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD) })
                addView(tv(item.optString("desc"), 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
                setOnClickListener {
                    val c = item.optString("cmd").split(" ").first { s -> s.isNotBlank() }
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
        val hasItems = items != null && items.length() > 0
        val arrow = tv("›", 20f, cSub).apply { setPadding(px(4), 0, px(10), 0) }
        val head = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(16), px(12), px(12), px(12))
            addView(LinearLayout(this@TelegramBotActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(tv(title, 15f, cText, true))
                if (desc.isNotEmpty()) addView(tv(desc, 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            if (hasItems) addView(arrow)
            addView(sw)
            setOnClickListener {
                if (hasItems) {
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
            val r = try { Bot.tgSet(this, key, value) } catch (e: Exception) { null }
            runOnUiThread {
                if (!alive) return@runOnUiThread
                if (r == null || !r.ok) {
                    revert()
                    toast(if (r == null) "No connection" else r.message("Couldn't change it (${r.code})"))
                }
            }
        }
    }

    private fun confirmRemove() {
        AlertDialog.Builder(this)
            .setTitle("Remove bot?")
            .setMessage("Vidro stops running this bot. The bot itself stays in your Telegram and you can connect it again any time.")
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Remove") { _, _ ->
                stopLoop()
                showLoading("Removing…")
                thread {
                    val r = try { Bot.tgLogout(this) } catch (e: Exception) { null }
                    runOnUiThread {
                        if (!alive) return@runOnUiThread
                        if (r == null) { toast("No connection"); showLoading("Checking your bot…"); refresh() }
                        else { Bot.tgClear(this); toast("Bot removed"); showWelcome() }
                    }
                }
            }
            .show()
    }

    private fun fallbackAuto(): JSONArray = JSONArray().apply {
        listOf(
            Triple("autoreact", "Auto react", "Reacts to messages with a random emoji"),
            Triple("autotyping", "Typing indicator", "Shows “typing…” while a command runs"),
            Triple("welcome", "Welcome messages", "Greets people who join or leave your groups")
        ).forEach { (k, t, d) -> put(JSONObject().put("key", k).put("title", t).put("desc", d)) }
    }

    private fun fallbackGroups(): JSONArray = JSONArray().apply {
        listOf(
            Triple("download", "Downloads", "Songs and videos from YouTube"),
            Triple("sticker", "Stickers", "Make stickers and get profile photos"),
            Triple("image", "Photo tools", "HD and effects for photos"),
            Triple("tools", "Tools", "Voice, translate, weather and more"),
            Triple("games", "Games", "Tic-tac-toe, quiz, truth or dare"),
            Triple("group", "Group tools", "Admin tools (make the bot an admin)")
        ).forEach { (k, t, d) -> put(JSONObject().put("key", k).put("title", t).put("desc", d)) }
    }
}
