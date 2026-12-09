package com.shamar.videosaver

import android.app.Activity
import android.app.Dialog
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * App updates. The app asks the license server (GET /api/update) what the newest version is:
 * {"code": 49, "name": "1.0.0", "url": "https://...apk or page...", "notes": "what is new"}
 * How the new file is delivered can be decided later: for now the "Update" button opens `url`.
 */
object Updater {
    sealed class Result {
        object UpToDate : Result()
        class Available(val name: String, val url: String, val notes: String) : Result()
        class Failed(val why: String) : Result()
    }

    fun currentCode(c: Context): Long = try {
        val i = c.packageManager.getPackageInfo(c.packageName, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) i.longVersionCode else @Suppress("DEPRECATION") i.versionCode.toLong()
    } catch (e: Exception) { 0L }

    fun currentName(c: Context): String = try {
        c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: ""
    } catch (e: Exception) { "" }

    /** Call from a background thread. */
    fun check(c: Context): Result {
        return try {
            val conn = URL(License.SERVER + "/api/update").openConnection() as HttpURLConnection
            conn.connectTimeout = 10_000
            conn.readTimeout = 10_000
            val http = conn.responseCode
            if (http == 404) return Result.Failed("Update info is not set up on the server yet.")
            val text = (if (http in 200..299) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() } ?: ""
            val j = JSONObject(text)
            val code = j.optLong("code", 0)
            if (code <= 0) return Result.Failed("No update has been published yet.")
            if (code > currentCode(c)) Result.Available(j.optString("name"), j.optString("url"), j.optString("notes"))
            else Result.UpToDate
        } catch (e: java.io.IOException) {
            Result.Failed("No connection. Check your internet and try again.")
        } catch (e: Exception) {
            Result.Failed("Could not read the update info.")
        }
    }
}

/** The dark grey colour used on the bottom buttons and in Settings. */
fun Activity.buttonBg(r: Float) = roundBg(Color.parseColor("#29372F"), r).apply {
    setStroke(resources.displayMetrics.density.toInt().coerceAtLeast(1), Color.parseColor("#324139"))
}

private fun Activity.roundBg(color: Int, r: Float) = GradientDrawable().apply {
    setColor(color)
    cornerRadius = r * resources.displayMetrics.density
}

/** Settings panel: slides in from the left and covers 3/4 of the screen. */
fun Activity.showSettingsDialog() {
    val dp = resources.displayMetrics.density
    fun px(v: Int) = (v * dp).toInt()
    val panelW = (resources.displayMetrics.widthPixels * 0.75f).toInt()
    val cPanel = Color.parseColor("#F4F1EA")
    val cCard = Color.parseColor("#FFFFFF")
    val cLine = Color.parseColor("#E4E0D6")
    val cSub = Color.parseColor("#6B756F")
    val cText = Color.parseColor("#16231E")

    var closeAnimated: () -> Unit = {}
    val d = object : Dialog(this, android.R.style.Theme_Material_NoActionBar) {
        @Deprecated("Deprecated in Java")
        override fun onBackPressed() = closeAnimated()
    }

    fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    // header: title + close icon on the right
    val closeBtn = ImageView(this).apply {
        setImageResource(R.drawable.ic_close)
        setColorFilter(cText)
        contentDescription = "Close"
        scaleType = ImageView.ScaleType.CENTER
        background = roundBg(cCard, 14f)
        setOnClickListener { closeAnimated() }
    }
    val header = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(px(12), px(12), px(12), px(12))
        addView(tv("Settings", 20f, cText, true).apply { setPadding(px(6), 0, 0, 0) },
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(closeBtn, LinearLayout.LayoutParams(px(35), px(35)))
    }

    // compact top-aligned logo + app name + live key time
    val keyLabel = tv("KEY VALID TIME", 9f, cSub, true).apply {
        letterSpacing = 0.12f
        gravity = Gravity.CENTER
    }
    val keyTime = tv(License.timeLeftLive(this), 16f, cText, true).apply {
        gravity = Gravity.CENTER
        typeface = Typeface.MONOSPACE
        setTypeface(typeface, Typeface.BOLD)
    }
    val keyDate = tv("", 10f, cSub).apply { gravity = Gravity.CENTER }
    fun refreshKey() {
        val t = License.timeLeftLive(this@showSettingsDialog)
        keyTime.text = t
        keyTime.setTextColor(
            when (t) {
                "Expired", "No active key" -> Color.parseColor("#C0392B")
                "Lifetime" -> Color.parseColor("#0F9D6E")
                else -> cText
            }
        )
        val dt = License.expiryDateText(this@showSettingsDialog)
        keyDate.text = if (dt.isEmpty()) "" else "Ends " + dt
        keyDate.visibility = if (dt.isEmpty()) View.GONE else View.VISIBLE
    }
    refreshKey()
    val versionCard = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.mipmap.ic_launcher)
            scaleType = ImageView.ScaleType.CENTER_CROP
            // round logo instead of a square box
            outlineProvider = object : android.view.ViewOutlineProvider() {
                override fun getOutline(v: View, o: android.graphics.Outline) { o.setOval(0, 0, v.width, v.height) }
            }
            clipToOutline = true
        }, LinearLayout.LayoutParams(px(51), px(51)))
        addView(tv("Vidro", 16f, cText, true).apply {
            gravity = Gravity.CENTER
            setPadding(0, px(4), 0, 0)
        }, LinearLayout.LayoutParams(-2, -2))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = roundBg(cCard, 20f)
            setPadding(px(18), px(8), px(18), px(8))
            addView(keyLabel, LinearLayout.LayoutParams(-2, -2))
            addView(keyTime, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(1) })
            addView(keyDate, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(1) })
        }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(10) })
    }

    // check update row
    val checkText = tv("Check update", 15f, cText, true)
    val versionText = tv("Version " + Updater.currentName(this), 12f, cSub).apply { setPadding(0, px(2), 0, 0) }
    val checkCol = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(px(12), 0, 0, 0)
        addView(checkText)
        addView(versionText)
    }
    val checkRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_reload)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(checkCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("›", 22f, cSub))
    }
    // invite friends row (above "Check update")
    val inviteRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_invite)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, 0, 0)
            addView(tv("Invite friends", 15f, cText, true))
            addView(tv("1 friend = 1 day free key", 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("\u203A", 22f, cSub))
        setOnClickListener { startActivity(Intent(this@showSettingsDialog, InviteActivity::class.java)) }
    }

    // WhatsApp status saver row
    val statusRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_share)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, 0, 0)
            addView(tv("Status saver", 15f, cText, true))
            addView(tv("Save WhatsApp statuses", 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("\u203A", 22f, cSub))
        setOnClickListener { startActivity(Intent(this@showSettingsDialog, StatusActivity::class.java)) }
    }
    // "Bots" row: tap to open the list of bots right under it (WhatsApp Bot now, more bots can be added below)
    val botsArrow = tv("\u203A", 22f, cSub)
    val botsList = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        visibility = View.GONE
        background = roundBg(cCard, 14f)
        setPadding(px(10), px(6), px(10), px(6))
    }
    fun botItem(title: String, sub: String, subColor: Int, iconBg: Int, open: () -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(px(8), px(8), px(6), px(8))
        isClickable = true
        isFocusable = true
        addView(FrameLayout(this@showSettingsDialog).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(iconBg) }
            addView(ImageView(this@showSettingsDialog).apply {
                setImageResource(R.drawable.ic_wa_bot)
                setColorFilter(Color.WHITE)
            }, FrameLayout.LayoutParams(px(12), px(12), Gravity.CENTER))
        }, LinearLayout.LayoutParams(px(20), px(20)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(10), 0, 0, 0)
            addView(tv(title, 13f, cText, true))
            addView(tv(sub, 10f, subColor))
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("\u203A", 18f, cSub))
        setOnClickListener { open() }
    }
    Bot.checkStillLinked(applicationContext)
    botsList.addView(botItem("WhatsApp Bot",
        if (Bot.confirmed(this)) "Linked \u2022 +" + Bot.number(this) else "Not linked",
        if (Bot.confirmed(this)) Color.parseColor("#0F9D6E") else cSub,
        Color.parseColor("#25D366")) { startActivity(Intent(this@showSettingsDialog, BotActivity::class.java)) })
    botsList.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(38) })
    botsList.addView(botItem("Telegram Bot",
        if (Bot.tgLinked(this)) "Connected \u2022 @" + Bot.tgUsername(this) else "Not connected",
        if (Bot.tgLinked(this)) Color.parseColor("#2AABEE") else cSub,
        Color.parseColor("#2AABEE")) { startActivity(Intent(this@showSettingsDialog, TelegramBotActivity::class.java)) })
    val botRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_wa_bot)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, 0, 0)
            addView(tv("Bots", 15f, cText, true))
            val linkedCount = (if (Bot.confirmed(this@showSettingsDialog)) 1 else 0) + (if (Bot.tgLinked(this@showSettingsDialog)) 1 else 0)
            addView(tv(when (linkedCount) { 0 -> "WhatsApp and Telegram bots"; 1 -> "1 bot linked"; else -> "$linkedCount bots linked" }, 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(botsArrow)
        setOnClickListener {
            val open = botsList.visibility != View.VISIBLE
            botsList.visibility = if (open) View.VISIBLE else View.GONE
            botsArrow.animate().rotation(if (open) 90f else 0f).setDuration(150).start()
            if (open) { botsList.alpha = 0f; botsList.translationY = -px(8).toFloat(); botsList.animate().alpha(1f).translationY(0f).setDuration(180).start() }
        }
    }
    val bubbleSub = tv(if (BubbleService.isOn(this)) "On \u2022 tap to turn off" else "Off \u2022 tap to turn on", 12f, cSub).apply { setPadding(0, px(2), 0, 0) }
    val bubbleRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_go)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, 0, 0)
            addView(tv("Floating button", 15f, cText, true))
            addView(bubbleSub)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("\u203A", 22f, cSub))
        setOnClickListener {
            BubbleService.toggle(this@showSettingsDialog)
            bubbleSub.text = if (BubbleService.isOn(this@showSettingsDialog)) "On \u2022 tap to turn off" else "Off \u2022 tap to turn on"
        }
    }
    val hideSub = tv(if (HideIcon.isHidden(this)) "Hidden \u2022 tap to show" else "Remove the icon from the home screen", 12f, cSub).apply { setPadding(0, px(2), 0, 0) }
    val hideRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_lock)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, 0, 0)
            addView(tv("Hide app icon", 15f, cText, true))
            addView(hideSub)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("\u203A", 22f, cSub))
        setOnClickListener {
            val act = this@showSettingsDialog
            if (HideIcon.isHidden(act)) {
                HideIcon.set(act, false)
                hideSub.text = "Remove the icon from the home screen"
                android.widget.Toast.makeText(act, "Icon is back", android.widget.Toast.LENGTH_SHORT).show()
            } else {
                android.app.AlertDialog.Builder(act)
                    .setTitle("Hide app icon?")
                    .setMessage("The icon disappears from the home screen and app list. The app keeps working.\n\nTo open it again, dial " + HideIcon.CODE + " in the Phone app. If that does not work on your phone, open Settings > Apps > Vidro > Open.")
                    .setPositiveButton("Hide") { _, _ ->
                        HideIcon.set(act, true)
                        hideSub.text = "Hidden \u2022 tap to show"
                        android.widget.Toast.makeText(act, "Icon hidden. Dial " + HideIcon.CODE + " to open", android.widget.Toast.LENGTH_LONG).show()
                    }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
        }
    }
    val vaultRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 14f)
        setPadding(px(16), 0, px(16), 0)
        isClickable = true
        isFocusable = true
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.drawable.ic_lock)
            setColorFilter(Color.parseColor("#0F9D6E"))
        }, LinearLayout.LayoutParams(px(22), px(22)))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, 0, 0)
            addView(tv("Private vault", 15f, cText, true))
            addView(tv("Hidden, locked videos", 12f, cSub).apply { setPadding(0, px(2), 0, 0) })
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("\u203A", 22f, cSub))
        setOnClickListener { startActivity(Intent(this@showSettingsDialog, VaultActivity::class.java)) }
    }

    // the row shows the live state (version / downloading with speed / ready) and opens the update card
    fun refreshUpdateRow() { versionText.text = AppUpdater.statusLine(this) }
    val updListener: () -> Unit = { refreshUpdateRow() }
    AppUpdater.listen(updListener)
    refreshUpdateRow()
    checkRow.setOnClickListener { AppUpdater.onRowClick(this) }

    val body = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        setPadding(px(14), px(10), px(14), px(14))
        addView(versionCard, LinearLayout.LayoutParams(-1, -2))
    }
    // stays at the very bottom of the panel; the result shows just above it
    val footer = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(px(14), 0, px(14), px(14))
        addView(botRow, LinearLayout.LayoutParams(-1, px(51)).apply { bottomMargin = px(6) })
        addView(botsList, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
        addView(bubbleRow, LinearLayout.LayoutParams(-1, px(51)).apply { bottomMargin = px(10) })
        addView(vaultRow, LinearLayout.LayoutParams(-1, px(51)).apply { bottomMargin = px(10) })
        addView(statusRow, LinearLayout.LayoutParams(-1, px(51)).apply { bottomMargin = px(10) })
        addView(inviteRow, LinearLayout.LayoutParams(-1, px(51)).apply { bottomMargin = px(10) })
        addView(hideRow, LinearLayout.LayoutParams(-1, px(51)).apply { bottomMargin = px(10) })
        addView(checkRow, LinearLayout.LayoutParams(-1, px(51)))
    }
    val panel = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setBackgroundColor(cPanel)
        isClickable = true   // taps on the panel must not close it
        addView(header, LinearLayout.LayoutParams(-1, -2))
        addView(View(this@showSettingsDialog).apply { setBackgroundColor(cLine) },
            LinearLayout.LayoutParams(-1, 1))
        addView(ScrollView(this@showSettingsDialog).apply { isFillViewport = true; addView(body, FrameLayout.LayoutParams(-1, -2)) },
            LinearLayout.LayoutParams(-1, 0, 1f))
        addView(footer, LinearLayout.LayoutParams(-1, -2))
    }
    // dark area on the right; tapping it closes the panel
    val scrim = View(this).apply {
        setBackgroundColor(Color.parseColor("#99000000"))
        alpha = 0f
        setOnClickListener { closeAnimated() }
    }
    val root = FrameLayout(this).apply {
        addView(scrim, FrameLayout.LayoutParams(-1, -1))
        addView(panel, FrameLayout.LayoutParams(panelW, -1, Gravity.START))
    }
    var closing = false
    closeAnimated = {
        if (!closing) {
            closing = true
            scrim.animate().alpha(0f).setDuration(180).start()
            panel.animate().translationX(-panelW.toFloat()).setDuration(180)
                .withEndAction { if (!isFinishing && !isDestroyed) d.dismiss() }.start()
        }
    }

    // real-time countdown: updates every second while the panel is open
    val ticker = android.os.Handler(android.os.Looper.getMainLooper())
    val tick = object : Runnable {
        override fun run() { refreshKey(); ticker.postDelayed(this, 1000) }
    }
    d.setOnShowListener { ticker.postDelayed(tick, 1000) }
    d.setOnDismissListener { ticker.removeCallbacks(tick); AppUpdater.unlisten(updListener) }

    d.setContentView(root)
    d.window?.apply {
        setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
        setWindowAnimations(0)
        statusBarColor = cPanel
        navigationBarColor = cPanel
        androidx.core.view.WindowCompat.getInsetsController(this, decorView).apply { isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true }
    }
    panel.translationX = -panelW.toFloat()
    d.show()
    scrim.animate().alpha(1f).setDuration(220).start()
    panel.animate().translationX(0f).setDuration(220)
        .setInterpolator(DecelerateInterpolator()).start()
}
