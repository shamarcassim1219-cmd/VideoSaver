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
import android.view.Window
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * App updates. The app asks the license server (GET /api/update) what the newest version is:
 * {"code": 48, "name": "1.12.11", "url": "https://...apk or page...", "notes": "what is new"}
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

private fun Activity.roundBg(color: Int, r: Float) = GradientDrawable().apply {
    setColor(color)
    cornerRadius = r * resources.displayMetrics.density
}

/** Small settings window (opened from the gear in the found-links list). */
fun Activity.showSettingsDialog() {
    val dp = resources.displayMetrics.density
    fun px(v: Int) = (v * dp).toInt()
    val d = Dialog(this)
    d.requestWindowFeature(Window.FEATURE_NO_TITLE)

    fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    val status = tv("", 13f, Color.parseColor("#9AA3B2")).apply { setPadding(0, px(10), 0, 0) }
    val updateBtn = tv("Update", 15f, Color.WHITE, true).apply {
        gravity = Gravity.CENTER
        background = roundBg(Color.parseColor("#3B82F6"), 12f)
        visibility = android.view.View.GONE
    }
    val checkBtn = tv("Check for updates", 15f, Color.WHITE, true).apply {
        gravity = Gravity.CENTER
        background = roundBg(Color.parseColor("#2A2F3A"), 12f)
    }
    var busy = false
    checkBtn.setOnClickListener {
        if (busy) return@setOnClickListener
        busy = true
        checkBtn.text = "Checking..."
        updateBtn.visibility = android.view.View.GONE
        val c = applicationContext
        thread {
            val r = Updater.check(c)
            runOnUiThread {
                busy = false
                checkBtn.text = "Check for updates"
                if (isFinishing) return@runOnUiThread
                when (r) {
                    is Updater.Result.UpToDate -> status.text = "You have the latest version."
                    is Updater.Result.Failed -> status.text = r.why
                    is Updater.Result.Available -> {
                        status.text = "New version " + r.name + " is available." +
                            (if (r.notes.isNotBlank()) "\n\n" + r.notes else "")
                        if (r.url.isNotBlank()) {
                            updateBtn.visibility = android.view.View.VISIBLE
                            updateBtn.setOnClickListener {
                                try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(r.url))) } catch (e: Exception) {}
                            }
                        }
                    }
                }
            }
        }
    }

    val card = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = roundBg(Color.parseColor("#15181E"), 18f)
        setPadding(px(20), px(18), px(20), px(16))
        addView(tv("Settings", 18f, Color.WHITE, true))
        addView(tv("Vidro " + Updater.currentName(this@showSettingsDialog), 13f, Color.parseColor("#9AA3B2")).apply {
            setPadding(0, px(4), 0, px(14))
        })
        addView(checkBtn, LinearLayout.LayoutParams(-1, px(48)))
        addView(status)
        addView(updateBtn, LinearLayout.LayoutParams(-1, px(48)).apply { topMargin = px(12) })
        addView(tv("Close", 15f, Color.parseColor("#8A94A8"), true).apply {
            gravity = Gravity.CENTER
            setOnClickListener { d.dismiss() }
        }, LinearLayout.LayoutParams(-1, px(46)).apply { topMargin = px(8) })
    }
    d.setContentView(card)
    d.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
    d.window?.setLayout((resources.displayMetrics.widthPixels * 0.9).toInt(), WindowManager.LayoutParams.WRAP_CONTENT)
    d.show()
}
