package com.shamar.videosaver

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Environment
import android.provider.MediaStore
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.MimeTypeMap
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/** Private vault: files live in the app's own storage, so the gallery and other apps never see them. */
object Vault {
    fun dir(c: Context) = File(c.filesDir, "vault").apply { mkdirs() }

    fun add(c: Context, src: Uri, name: String): Boolean = try {
        var f = File(dir(c), name.replace(Regex("[\\\\/:*?\"<>|]"), "_"))
        var n = 1
        while (f.exists()) { f = File(dir(c), "${n}_" + f.name); n++ }
        c.contentResolver.openInputStream(src)!!.use { i -> f.outputStream().use { o -> i.copyTo(o) } }
        f.length() > 0
    } catch (e: Exception) { false }

    fun mime(f: File): String =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(f.extension.lowercase()) ?: "video/mp4"

    private fun prefs(c: Context) = c.getSharedPreferences("vault", Context.MODE_PRIVATE)
    private fun hash(salt: String, pin: String) =
        MessageDigest.getInstance("SHA-256").digest((salt + pin).toByteArray()).joinToString("") { "%02x".format(it) }

    fun hasPin(c: Context) = prefs(c).contains("pin")
    fun clear(c: Context) = prefs(c).edit().clear().apply()
    fun setPin(c: Context, pin: String) {
        val salt = java.util.UUID.randomUUID().toString()
        prefs(c).edit().putString("salt", salt).putString("pin", hash(salt, pin)).putInt("len", pin.length).apply()
    }
    fun pinLen(c: Context) = prefs(c).getInt("len", 0)

    val questions = listOf(
        "Mother's first name", "Father's first name", "Name of your first school",
        "Your best friend's name", "Name of your first pet", "City where you were born"
    )
    private fun norm(a: String) = a.trim().lowercase().replace(Regex("\\s+"), " ")

    fun hasRecovery(c: Context) = prefs(c).contains("a1")
    fun recoveryQuestions(c: Context) = listOf(prefs(c).getString("q1", "") ?: "", prefs(c).getString("q2", "") ?: "")
    fun setRecovery(c: Context, q1: String, a1: String, q2: String, a2: String) {
        val salt = prefs(c).getString("salt", "") ?: ""
        prefs(c).edit().putString("q1", q1).putString("a1", hash(salt + "q1", norm(a1)))
            .putString("q2", q2).putString("a2", hash(salt + "q2", norm(a2))).apply()
    }
    fun checkRecovery(c: Context, a1: String, a2: String): Boolean {
        val p = prefs(c); val salt = p.getString("salt", "") ?: ""
        return hash(salt + "q1", norm(a1)) == p.getString("a1", null) && hash(salt + "q2", norm(a2)) == p.getString("a2", null)
    }
    /** New passcode after the recovery answers were right; the answers stay valid. */
    fun resetPin(c: Context, pin: String) {
        val p = prefs(c); val salt = p.getString("salt", "") ?: ""
        p.edit().putString("pin", hash(salt, pin)).putInt("len", pin.length).apply()
    }

    fun checkPin(c: Context, pin: String): Boolean {
        val p = prefs(c)
        return hash(p.getString("salt", "") ?: "", pin) == p.getString("pin", null)
    }
}

class VaultActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#000000")
    private val cCard = Color.parseColor("#1C1C1E")
    private val cText = Color.parseColor("#FFFFFF")
    private val cSub = Color.parseColor("#8E8E93")
    private val cGreen = Color.parseColor("#34C759")

    private lateinit var content: LinearLayout
    private var unlocked = false
    private val thumbs = HashMap<String, Bitmap?>()

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun shape(fill: Int, r: Int) = GradientDrawable().apply { setColor(fill); cornerRadius = px(r).toFloat() }
    private fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }
    private fun btn(t: String, primary: Boolean, onClick: () -> Unit) = tv(t, 15f, Color.WHITE, true).apply {
        gravity = Gravity.CENTER
        background = shape(if (primary) cGreen else Color.parseColor("#2C2C2E"), 16)
        setPadding(px(14), px(14), px(14), px(14))
        setOnClickListener { onClick() }
    }
    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_SHORT).show()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        // no screenshots / no preview in the recent-apps list
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(14), px(8), px(14), px(20)) }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(12), px(14), px(8))
            addView(tv("‹", 30f, cText, true).apply { setPadding(px(8), 0, px(14), px(4)); setOnClickListener { finish() } })
            addView(tv("Private vault", 20f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(top, LinearLayout.LayoutParams(-1, -2))
            addView(ScrollView(this@VaultActivity).apply { addView(content, FrameLayout.LayoutParams(-1, -2)) },
                LinearLayout.LayoutParams(-1, 0, 1f))
        })
        // an old passcode made before recovery questions existed, with nothing in the vault: start over with the new setup
        if (Vault.hasPin(this) && !Vault.hasRecovery(this) && (Vault.dir(this).listFiles()?.isEmpty() != false)) Vault.clear(this)
        lockScreen()
    }

    override fun onResume() {
        super.onResume()
        License.watch(this)
    }

    override fun onPause() {
        License.unwatch()
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        // the fingerprint window itself can hide this screen on some phones: that must not lock it again
        if (authBusy || isChangingConfigurations || playing) return
        // leaving the app locks the vault; the lock screen is drawn when the person comes back
        unlocked = false
        relock = true
    }

    override fun onStart() {
        super.onStart()
        if (relock && !unlocked) { relock = false; lockScreen() }
    }

    private var authBusy = false
    private var relock = false

    private var playing = false
    override fun onRestart() { super.onRestart(); playing = false }

    private var entered = ""
    private var firstPin: String? = null
    private val dots = ArrayList<View>()
    private lateinit var lockTitle: TextView

    private fun drawDots(n: Int, total: Int) {
        dots.forEachIndexed { i, v ->
            v.visibility = if (i < total) View.VISIBLE else View.GONE
            (v as TextView).text = if (i < n) "\u25CF" else ""
            v.background = GradientDrawable().apply {
                setColor(cCard); cornerRadius = px(10).toFloat()
                setStroke(px(if (i == n) 2 else 1), if (i == n) cGreen else Color.parseColor("#48484A"))
            }
        }
    }

    private fun shake() {
        val row = dots.firstOrNull()?.parent as? View ?: return
        row.animate().translationX(px(14).toFloat()).setDuration(50).withEndAction {
            row.animate().translationX(-px(14).toFloat()).setDuration(50).withEndAction {
                row.animate().translationX(0f).setDuration(50).start()
            }.start()
        }.start()
    }

    private fun onDigits() {
        val setting = !Vault.hasPin(this) || resetting
        val need = if (setting) 6 else Vault.pinLen(this).takeIf { it > 0 } ?: 4
        drawDots(entered.length, maxOf(need, entered.length).coerceAtMost(8))
        if (setting) {
            if (entered.length < 6) return
            val p = entered
            content.postDelayed({
                if (firstPin == null) {
                    firstPin = p; entered = ""; lockTitle.text = "Enter it again"; drawDots(0, 6)
                } else if (firstPin == p) {
                    if (resetting) Vault.resetPin(this, p) else Vault.setPin(this, p)
                    firstPin = null; entered = ""; unlocked = true
                    if (resetting || Vault.hasRecovery(this)) { resetting = false; showFiles() } else recoverySetup()
                } else {
                    firstPin = null; entered = ""; lockTitle.text = "Not the same. Try again"; shake(); drawDots(0, 6)
                }
            }, 150)
            return
        }
        if (entered.length < need && Vault.pinLen(this) > 0) return
        if (entered.length < 4) return
        if (Vault.checkPin(this, entered)) {
            entered = ""; unlocked = true; content.postDelayed({ showFiles() }, 120)
        } else if (Vault.pinLen(this) > 0 || entered.length >= 8) {
            content.postDelayed({ entered = ""; lockTitle.text = "Wrong passcode"; shake(); drawDots(0, need) }, 150)
        }
    }

    private fun lockScreen() {
        if (unlocked) { showFiles(); return }
        entered = ""
        content.removeAllViews()
        content.gravity = Gravity.CENTER_HORIZONTAL
        val setting = !Vault.hasPin(this) || resetting
        content.addView(ImageView(this).apply { setImageResource(R.drawable.ic_lock); setColorFilter(cGreen) },
            LinearLayout.LayoutParams(px(34), px(34)).apply { topMargin = px(30); bottomMargin = px(12) })
        lockTitle = tv(if (resetting) "Set a new 6-digit passcode" else if (setting) "Set a 6-digit passcode" else "Enter passcode", 18f, cText, true)
        content.addView(lockTitle)
        if (setting) content.addView(tv("If you forget it, the vault cannot be opened.", 12f, cSub).apply { setPadding(0, px(4), 0, 0) })
        val dotRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER }
        dots.clear()
        repeat(8) {
            val v = TextView(this).apply { gravity = Gravity.CENTER; textSize = 16f; setTextColor(cText) }
            dots.add(v)
            dotRow.addView(v, LinearLayout.LayoutParams(px(42), px(50)).apply { setMargins(px(4), 0, px(4), 0) })
        }
        content.addView(dotRow, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(22); bottomMargin = px(36) })
        drawDots(0, if (setting) 6 else Vault.pinLen(this).takeIf { it > 0 } ?: 4)

        val size = px(74)
        fun key(label: String, onTap: () -> Unit) = TextView(this).apply {
            text = label; textSize = 28f; gravity = Gravity.CENTER; setTextColor(cText)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#2C2C2E")) }
            setOnClickListener { onTap() }
        }
        fun digit(d: String) = key(d) { if (entered.length < 8) { entered += d; onDigits() } }
        val rows = listOf(listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9"))
        for (r in rows) {
            content.addView(LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER
                r.forEach { addView(digit(it), LinearLayout.LayoutParams(size, size).apply { setMargins(px(12), 0, px(12), 0) }) }
            }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
        }
        val fp = ImageView(this).apply {
            setImageResource(R.drawable.ic_lock); setColorFilter(cGreen); scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Fingerprint"
            visibility = if (setting) View.INVISIBLE else View.VISIBLE
            setOnClickListener { fingerprint() }
        }
        val del = TextView(this).apply {
            text = "\u232B"; textSize = 24f; gravity = Gravity.CENTER; setTextColor(cText)
            setOnClickListener { if (entered.isNotEmpty()) { entered = entered.dropLast(1); onDigits() } }
        }
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER
            addView(fp, LinearLayout.LayoutParams(size, size).apply { setMargins(px(12), 0, px(12), 0) })
            addView(digit("0"), LinearLayout.LayoutParams(size, size).apply { setMargins(px(12), 0, px(12), 0) })
            addView(del, LinearLayout.LayoutParams(size, size).apply { setMargins(px(12), 0, px(12), 0) })
        }, LinearLayout.LayoutParams(-1, -2))
        if (!setting) content.addView(tv("Forgot passcode?", 14f, cGreen, true).apply {
            gravity = Gravity.CENTER; setPadding(0, px(22), 0, px(10)); setOnClickListener { forgot() }
        }, LinearLayout.LayoutParams(-1, -2))
        if (!setting) fingerprint()
    }

    private var resetting = false

    private fun field(h: String) = android.widget.EditText(this).apply {
        hint = h; textSize = 15f; setTextColor(cText); setHintTextColor(cSub); setSingleLine()
        background = shape(cCard, 12); setPadding(px(14), px(12), px(14), px(12))
    }

    private fun picker(start: String, onPick: (String) -> Unit) = tv(start, 15f, cText, true).apply {
        background = shape(Color.parseColor("#2C2C2E"), 12); setPadding(px(14), px(12), px(14), px(12))
        setOnClickListener {
            android.app.AlertDialog.Builder(this@VaultActivity).setTitle("Choose a question")
                .setItems(Vault.questions.toTypedArray()) { _, i -> text = Vault.questions[i] + "  \u25BE"; onPick(Vault.questions[i]) }
                .show()
        }
    }

    /** Two questions and answers that can reset a forgotten passcode. */
    private fun recoverySetup() {
        content.removeAllViews()
        content.gravity = Gravity.NO_GRAVITY
        var q1 = Vault.questions[0]; var q2 = Vault.questions[1]
        content.addView(tv("Recovery questions", 20f, cText, true).apply { setPadding(0, px(16), 0, px(4)) })
        content.addView(tv("If you forget your passcode, these answers let you set a new one. Use answers only you know.", 13f, cSub).apply { setPadding(0, 0, 0, px(16)) })
        val a1 = field("Answer"); val a2 = field("Answer")
        content.addView(picker(q1 + "  \u25BE") { q1 = it }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(6) })
        content.addView(a1, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        content.addView(picker(q2 + "  \u25BE") { q2 = it }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(6) })
        content.addView(a2, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(18) })
        content.addView(btn("Save", true) {
            when {
                q1 == q2 -> toast("Choose two different questions")
                a1.text.trim().length < 2 || a2.text.trim().length < 2 -> toast("Fill in both answers")
                else -> { Vault.setRecovery(this, q1, a1.text.toString(), q2, a2.text.toString()); toast("Saved"); showFiles() }
            }
        }, LinearLayout.LayoutParams(-1, -2))
    }

    private var forgotTries = 0
    private var forgotBlockUntil = 0L

    private fun forgot() {
        if (!Vault.hasRecovery(this)) {
            android.app.AlertDialog.Builder(this).setTitle("No recovery questions")
                .setMessage("Recovery questions were not set for this vault, so the passcode cannot be reset.")
                .setPositiveButton("OK", null).show()
            return
        }
        content.removeAllViews()
        content.gravity = Gravity.NO_GRAVITY
        val qs = Vault.recoveryQuestions(this)
        content.addView(tv("Forgot passcode", 20f, cText, true).apply { setPadding(0, px(16), 0, px(4)) })
        content.addView(tv("Answer your recovery questions to set a new passcode.", 13f, cSub).apply { setPadding(0, 0, 0, px(16)) })
        val a1 = field("Answer"); val a2 = field("Answer")
        content.addView(tv(qs[0], 14f, cText, true).apply { setPadding(px(2), 0, 0, px(6)) })
        content.addView(a1, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        content.addView(tv(qs[1], 14f, cText, true).apply { setPadding(px(2), 0, 0, px(6)) })
        content.addView(a2, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(18) })
        content.addView(btn("Continue", true) {
            val now = System.currentTimeMillis()
            if (now < forgotBlockUntil) { toast("Too many tries. Wait a few minutes."); return@btn }
            if (Vault.checkRecovery(this, a1.text.toString(), a2.text.toString())) {
                forgotTries = 0; resetting = true; firstPin = null; lockScreen()
            } else {
                forgotTries++
                if (forgotTries >= 5) { forgotTries = 0; forgotBlockUntil = now + 5 * 60_000 }
                toast("Wrong answers")
            }
        }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
        content.addView(btn("Back", false) { lockScreen() }, LinearLayout.LayoutParams(-1, -2))
    }

    private fun fingerprint() {
        if (authBusy || unlocked) return
        try {
            authBusy = true
            val bp = android.hardware.biometrics.BiometricPrompt.Builder(this)
                .setTitle("Unlock vault")
                .setNegativeButton("Use passcode", mainExecutor) { _, _ -> authBusy = false }
                .build()
            bp.authenticate(CancellationSignal(), mainExecutor, object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) {
                    authBusy = false
                    relock = false
                    unlocked = true
                    showFiles()
                }

                override fun onAuthenticationError(code: Int, msg: CharSequence?) {
                    authBusy = false
                }
            })
        } catch (e: Exception) {
            authBusy = false
        }
    }

    private val durations = HashMap<String, String>()

    private fun sizeText(b: Long) = if (b >= 1L shl 30) "%.1f GB".format(b / 1073741824.0) else "%.0f MB".format(b / 1048576.0)

    private fun badge(t: String) = tv(t, 10f, Color.WHITE, true).apply {
        background = shape(Color.parseColor("#99000000"), 5)
        setPadding(px(5), px(1), px(5), px(1))
    }

    private fun tile(file: File, w: Int, h: Int, big: Boolean): View {
        val iv = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = shape(Color.parseColor("#2C2C2E"), if (big) 16 else 8)
            clipToOutline = true
        }
        val dur = badge(durations[file.absolutePath] ?: "")
        dur.visibility = if (dur.text.isEmpty()) View.GONE else View.VISIBLE
        val m = Vault.mime(file)
        return FrameLayout(this).apply {
            addView(iv, FrameLayout.LayoutParams(w, h))
            if (m.startsWith("audio/")) addView(tv("\u266B", if (big) 40f else 24f, cGreen, true), FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
            else if (big) addView(tv("\u25B6", 34f, Color.WHITE, true), FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
            if (big) addView(badge("Last added"), FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.START).apply { setMargins(px(8), px(8), 0, 0) })
            addView(dur, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.END).apply { setMargins(0, 0, px(5), px(5)) })
            setOnClickListener { actions(file) }
            loadThumb(file, iv, dur)
        }
    }

    private fun showFiles() {
        content.removeAllViews()
        content.gravity = Gravity.NO_GRAVITY
        val files = Vault.dir(this).listFiles()?.filter { it.isFile }?.sortedByDescending { it.lastModified() } ?: emptyList()
        if (files.isEmpty()) {
            content.addView(tv("Your vault is empty", 18f, cText, true).apply { setPadding(0, px(30), 0, px(8)) })
            content.addView(tv("Go to Downloads, hold a video to select it, then tap the lock icon to move it here.", 14f, cSub))
            return
        }
        content.addView(tv("${files.size} files \u2022 " + sizeText(files.sumOf { it.length() }), 13f, cSub).apply { setPadding(px(2), 0, 0, px(10)) })
        val full = resources.displayMetrics.widthPixels - px(28)
        content.addView(tile(files[0], full, (full * 0.56f).toInt(), true), LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        content.addView(tv("All", 17f, cText, true).apply { setPadding(px(2), 0, 0, px(8)) })
        val cols = 3
        val gap = px(3)
        val w = (full - gap * (cols - 1)) / cols
        var row: LinearLayout? = null
        files.forEachIndexed { idx, file ->
            if (idx % cols == 0) {
                row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
                content.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = gap })
            }
            row!!.addView(tile(file, w, w, false), LinearLayout.LayoutParams(w, w).apply { rightMargin = if (idx % cols < cols - 1) gap else 0 })
        }
    }

    private fun loadThumb(file: File, iv: ImageView, dur: TextView) {
        val k = file.absolutePath
        if (thumbs.containsKey(k)) { iv.setImageBitmap(thumbs[k]); return }
        thread {
            var bmp: Bitmap? = null
            var d = ""
            try {
                val m = Vault.mime(file)
                if (m.startsWith("video/") || m.startsWith("audio/")) {
                    val r = MediaMetadataRetriever()
                    try {
                        r.setDataSource(file.absolutePath)
                        val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                        if (ms > 0) { val sec = ms / 1000; d = "%d:%02d".format(sec / 60, sec % 60) }
                        if (m.startsWith("video/")) bmp = r.getFrameAtTime(1_000_000)
                    } finally { try { r.release() } catch (e: Exception) { } }
                } else if (m.startsWith("image/")) {
                    val o = android.graphics.BitmapFactory.Options().apply { inSampleSize = 4 }
                    bmp = android.graphics.BitmapFactory.decodeFile(file.absolutePath, o)
                }
            } catch (e: Exception) { }
            runOnUiThread {
                thumbs[k] = bmp; durations[k] = d; iv.setImageBitmap(bmp)
                dur.text = d; dur.visibility = if (d.isEmpty()) View.GONE else View.VISIBLE
            }
        }
    }

    private fun actions(file: File) {
        val d = android.app.Dialog(this)
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        d.setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(cCard, 22)
            setPadding(px(18), px(18), px(18), px(18))
            addView(tv(file.name, 15f, cText, true).apply { maxLines = 2; setPadding(0, 0, 0, px(12)) })
            addView(btn("Play", true) { d.dismiss(); play(file) }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            addView(btn("Move back to Downloads", false) { d.dismiss(); restore(file) }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            addView(btn("Delete", false) {
                d.dismiss()
                android.app.AlertDialog.Builder(this@VaultActivity).setTitle("Delete for good?").setMessage(file.name)
                    .setPositiveButton("Delete") { _, _ -> file.delete(); showFiles() }
                    .setNegativeButton("Cancel", null).show()
            }, LinearLayout.LayoutParams(-1, -2))
        })
        d.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        d.window?.setLayout((resources.displayMetrics.widthPixels * 0.85f).toInt(), ViewGroup.LayoutParams.WRAP_CONTENT)
        d.show()
    }

    private fun play(file: File) {
        val m = Vault.mime(file)
        if (!m.startsWith("video/") && !m.startsWith("audio/")) { toast("Only videos and sound can be opened here"); return }
        playing = true
        startActivity(Intent(this, PlayerActivity::class.java)
            .putExtra("uri", Uri.fromFile(file).toString()).putExtra("name", file.name).putExtra("mime", m))
    }

    private fun restore(file: File) {
        thread {
            val ok = try {
                val v = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, file.name)
                    put(MediaStore.Downloads.MIME_TYPE, Vault.mime(file))
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver")
                }
                val dst = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: throw Exception()
                file.inputStream().use { i -> contentResolver.openOutputStream(dst)!!.use { o -> i.copyTo(o) } }
                file.delete()
                true
            } catch (e: Exception) { false }
            runOnUiThread { toast(if (ok) "Moved to Downloads/VideoSaver" else "Could not move"); showFiles() }
        }
    }
}
