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

/** Settings panel: slides in from the RIGHT and covers 3/4 of the screen. Only the logo, the key time and "Check update". */
fun Activity.showSettingsDialog() {
    val dp = resources.displayMetrics.density
    fun px(v: Int) = (v * dp).toInt()
    val act = this
    val panelW = (resources.displayMetrics.widthPixels * 0.75f).toInt()
    val cPanel = Color.parseColor("#F4F1EA")
    val cCard = Color.parseColor("#FFFFFF")
    val cLine = Color.parseColor("#E4E0D6")
    val cSub = Color.parseColor("#6B756F")
    val cText = Color.parseColor("#16231E")
    val green = Color.parseColor("#0F9D6E")

    var closeAnimated: () -> Unit = {}
    val d = object : Dialog(this, android.R.style.Theme_Material_NoActionBar) {
        @Deprecated("Deprecated in Java")
        override fun onBackPressed() = closeAnimated()
    }

    fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    // header: title + close icon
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

    // logo + app name + live key time
    val keyLabel = tv("KEY VALID TIME", 9f, cSub, true).apply { letterSpacing = 0.12f; gravity = Gravity.CENTER }
    val keyTime = tv(License.timeLeftLive(this), 16f, cText, true).apply {
        gravity = Gravity.CENTER
        typeface = Typeface.MONOSPACE
        setTypeface(typeface, Typeface.BOLD)
    }
    val keyDate = tv("", 10f, cSub).apply { gravity = Gravity.CENTER }
    fun refreshKey() {
        val t = License.timeLeftLive(act)
        keyTime.text = t
        keyTime.setTextColor(
            when (t) {
                "Expired", "No active key" -> Color.parseColor("#C0392B")
                "Lifetime" -> green
                else -> cText
            }
        )
        val dt = License.expiryDateText(act)
        keyDate.text = if (dt.isEmpty()) "" else "Ends " + dt
        keyDate.visibility = if (dt.isEmpty()) View.GONE else View.VISIBLE
    }
    refreshKey()
    val versionCard = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        addView(ImageView(act).apply {
            setImageResource(R.mipmap.ic_launcher)
            scaleType = ImageView.ScaleType.CENTER_CROP
            outlineProvider = object : android.view.ViewOutlineProvider() {
                override fun getOutline(v: View, o: android.graphics.Outline) { o.setOval(0, 0, v.width, v.height) }
            }
            clipToOutline = true
        }, LinearLayout.LayoutParams(px(56), px(56)))
        addView(tv("Vidro", 16f, cText, true).apply { gravity = Gravity.CENTER; setPadding(0, px(4), 0, 0) }, LinearLayout.LayoutParams(-2, -2))
        addView(LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = roundBg(cCard, 20f)
            setPadding(px(18), px(8), px(18), px(8))
            addView(keyLabel, LinearLayout.LayoutParams(-2, -2))
            addView(keyTime, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(1) })
            addView(keyDate, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(1) })
        }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(10) })
    }

    // check update: shows the live state (version / downloading with speed / ready) and opens the update card
    val updSub = tv("Version " + Updater.currentName(this), 12f, cSub).apply { setPadding(0, px(2), 0, 0) }
    fun refreshUpdateRow() { updSub.text = AppUpdater.statusLine(act) }
    val updListener: () -> Unit = { refreshUpdateRow() }
    AppUpdater.listen(updListener)
    refreshUpdateRow()
    val checkRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 16f)
        setPadding(px(12), px(10), px(14), px(10))
        minimumHeight = px(58)
        isClickable = true
        isFocusable = true
        addView(FrameLayout(act).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cPanel) }
            addView(ImageView(act).apply { setImageResource(R.drawable.ic_reload); setColorFilter(green) },
                FrameLayout.LayoutParams(px(20), px(20), Gravity.CENTER))
        }, LinearLayout.LayoutParams(px(38), px(38)))
        addView(LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, px(6), 0)
            addView(tv("Check update", 15f, cText, true))
            addView(updSub)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("›", 22f, cSub))
        setOnClickListener { AppUpdater.onRowClick(act) }
    }

    // logout: sits right under "Check update"; asks first, and leaves only after the logout really worked
    val red = Color.parseColor("#D32F2F")
    fun confirmLogout() {
        val cd = Dialog(act)
        cd.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        cd.setCancelable(true)
        var busy = false
        fun dlgBtn(t: String, fill: Int) = TextView(act).apply {
            text = t; textSize = 15f; gravity = Gravity.CENTER
            setTextColor(Color.WHITE); setTypeface(typeface, Typeface.BOLD)
            background = roundBg(fill, 12f)
        }
        val cancelBtn = dlgBtn("Cancel", green)
        val outBtn = dlgBtn("Logout", red)
        cancelBtn.setOnClickListener { if (!busy) cd.dismiss() }
        outBtn.setOnClickListener {
            if (busy) return@setOnClickListener
            busy = true
            outBtn.text = "Logging out…"
            outBtn.alpha = 0.7f
            cancelBtn.alpha = 0.5f
            cd.setCancelable(false)
            thread {
                val ok = License.logout(applicationContext)
                runOnUiThread {
                    if (ok) {
                        // success: only now leave the app screens and open the key screen
                        License.unwatch()
                        android.widget.Toast.makeText(act, "Logged out successfully", android.widget.Toast.LENGTH_SHORT).show()
                        cd.dismiss()
                        d.dismiss()
                        startActivity(
                            Intent(act, LicenseActivity::class.java)
                                .putExtra("loggedOut", true)
                                .putExtra("next", Intent(act, MainActivity::class.java))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                        )
                        finish()
                    } else {
                        // failed: stay logged in, nothing changes
                        busy = false
                        outBtn.text = "Logout"
                        outBtn.alpha = 1f
                        cancelBtn.alpha = 1f
                        cd.setCancelable(true)
                        android.widget.Toast.makeText(act, "Logout failed. Please try again.", android.widget.Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
        val card = LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            background = roundBg(cCard, 18f)
            setPadding(px(22), px(22), px(22), px(18))
            addView(tv("Logout?", 18f, cText, true))
            addView(tv("You will be logged out and need your key to use Vidro again.", 14f, cSub)
                .apply { setPadding(0, px(8), 0, px(20)) })
            addView(LinearLayout(act).apply {
                orientation = LinearLayout.HORIZONTAL
                addView(cancelBtn, LinearLayout.LayoutParams(0, px(42), 1f).apply { rightMargin = px(8) })
                addView(outBtn, LinearLayout.LayoutParams(0, px(42), 1f))
            })
        }
        cd.setContentView(card)
        cd.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            setLayout((resources.displayMetrics.widthPixels * 0.86f).toInt(), WindowManager.LayoutParams.WRAP_CONTENT)
        }
        cd.show()
    }
    val logoutRow = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cCard, 16f)
        setPadding(px(12), px(10), px(14), px(10))
        minimumHeight = px(58)
        isClickable = true
        isFocusable = true
        addView(FrameLayout(act).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#FBE9E7")) }
            addView(tv("⎋", 18f, red, true).apply { gravity = Gravity.CENTER },
                FrameLayout.LayoutParams(-1, -1, Gravity.CENTER))
        }, LinearLayout.LayoutParams(px(38), px(38)))
        addView(tv("Logout", 15f, red, true).apply { setPadding(px(12), 0, px(6), 0) },
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        setOnClickListener { confirmLogout() }
    }

    val body = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(px(14), px(14), px(14), px(14))
        addView(versionCard, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(22) })
        addView(checkRow, LinearLayout.LayoutParams(-1, -2))
        addView(logoutRow, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
    }
    val panel = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setBackgroundColor(cPanel)
        isClickable = true   // taps on the panel must not close it
        addView(header, LinearLayout.LayoutParams(-1, -2))
        addView(View(act).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1))
        addView(ScrollView(act).apply { isFillViewport = true; addView(body, FrameLayout.LayoutParams(-1, -2)) },
            LinearLayout.LayoutParams(-1, 0, 1f))
    }
    // dark area on the left; tapping it closes the panel
    val scrim = View(this).apply {
        setBackgroundColor(Color.parseColor("#99000000"))
        alpha = 0f
        setOnClickListener { closeAnimated() }
    }
    val root = FrameLayout(this).apply {
        addView(scrim, FrameLayout.LayoutParams(-1, -1))
        addView(panel, FrameLayout.LayoutParams(panelW, -1, Gravity.END))
    }
    var closing = false
    closeAnimated = {
        if (!closing) {
            closing = true
            scrim.animate().alpha(0f).setDuration(180).start()
            panel.animate().translationX(panelW.toFloat()).setDuration(180)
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
    panel.translationX = panelW.toFloat()
    d.show()
    scrim.animate().alpha(1f).setDuration(220).start()
    panel.animate().translationX(0f).setDuration(220)
        .setInterpolator(DecelerateInterpolator()).start()
}
