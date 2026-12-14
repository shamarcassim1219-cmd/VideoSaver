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
        var f = File(dir(c), safeFileName(name, 120, "file"))
        var n = 1
        while (f.exists()) { f = File(dir(c), "${n}_" + f.name); n++ }
        c.contentResolver.openInputStream(src)!!.use { i -> VaultCrypto.encrypt(c, i, f) }
        VaultCrypto.plainSize(f) > 0
    } catch (e: Exception) { false }

    fun mime(f: File): String =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(f.extension.lowercase()) ?: "video/mp4"

    private fun prefs(c: Context) = c.getSharedPreferences("vault", Context.MODE_PRIVATE)
    private fun hash(salt: String, pin: String) =
        MessageDigest.getInstance("SHA-256").digest((salt + pin).toByteArray()).joinToString("") { "%02x".format(it) }

    const val MAX_TRIES = 5
    fun fails(c: Context) = prefs(c).getInt("fails", 0)
    fun setFails(c: Context, n: Int) = prefs(c).edit().putInt("fails", n).commit()

    /** Deletes every file in the vault and its passcode, questions and hint. */
    fun erase(c: Context) {
        dir(c).listFiles()?.forEach { it.deleteRecursively() }
        val keep = prefs(c)
        keep.edit().clear().commit()
    }

    fun hasPin(c: Context) = prefs(c).contains("pin")
    fun clear(c: Context) = prefs(c).edit().clear().apply()
    fun setPin(c: Context, pin: String) {
        val salt = java.util.UUID.randomUUID().toString()
        prefs(c).edit().putString("salt", salt).putString("pin", hash(salt, pin)).putInt("len", pin.length).apply()
    }
    fun pinLen(c: Context) = prefs(c).getInt("len", 0)

    private fun norm(a: String) = a.trim().lowercase().replace(Regex("\\s+"), " ")

    val questions = listOf(
        "Mother's first name", "Father's first name", "Name of your first school", "Your best friend's name",
        "Name of your first pet", "City where you were born", "Your favourite teacher's name", "Your childhood nickname"
    )

    /** Recovery: two questions only the person knows, and an optional hint. */
    fun hasRecovery(c: Context) = prefs(c).contains("a1")
    fun hint(c: Context) = prefs(c).getString("hint", "") ?: ""
    fun recoveryQuestions(c: Context) = listOf(prefs(c).getString("q1", "") ?: "", prefs(c).getString("q2", "") ?: "")

    fun setRecovery(c: Context, q1: String, a1: String, q2: String, a2: String, hint: String) {
        val salt = prefs(c).getString("salt", "") ?: ""
        prefs(c).edit().putString("q1", q1).putString("a1", hash(salt + "q1", norm(a1)))
            .putString("q2", q2).putString("a2", hash(salt + "q2", norm(a2))).putString("hint", hint.trim()).apply()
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
    // same look as the Vidro home screen: cream page, white cards, green accent
    private val cBg = Color.parseColor("#F4F1EA")
    private val cCard = Color.parseColor("#FFFFFF")
    private val cText = Color.parseColor("#16231E")
    private val cSub = Color.parseColor("#6B756F")
    private val cChip = Color.parseColor("#EDE9DF")
    /** the vault's own colour (chosen inside the vault) */
    private var accent = Color.parseColor("#0F9D6E")
    private val cGreen get() = accent

    private lateinit var content: LinearLayout
    private var unlocked = false
    private val thumbs = HashMap<String, Bitmap?>()

    private fun px(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun shape(fill: Int, r: Int) = GradientDrawable().apply { setColor(fill); cornerRadius = px(r).toFloat() }
    private fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }
    private fun btn(t: String, primary: Boolean, onClick: () -> Unit) = tv(t, 15f, if (primary) Color.WHITE else cText, true).apply {
        gravity = Gravity.CENTER
        background = shape(if (primary) cGreen else cChip, 16)
        setPadding(px(14), px(14), px(14), px(14))
        setOnClickListener { onClick() }
    }
    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_SHORT).show()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        accent = getSharedPreferences("vault", MODE_PRIVATE).getInt("color", accent)
        window.statusBarColor = cBg
        window.navigationBarColor = cBg
        androidx.core.view.WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true
        }
        // no screenshots / no preview in the recent-apps list
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(px(14), px(8), px(14), px(20)) }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(10), px(12), px(14), px(8))
            addView(tv("‹", 30f, cText, true).apply { setPadding(px(8), 0, px(14), px(4)); setOnClickListener { finish() } })
            addView(tv("Private vault", 20f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
            addBtn = tv("+", 30f, cGreen, true).apply {
                gravity = Gravity.CENTER
                contentDescription = "Add from gallery"
                visibility = View.GONE
                setOnClickListener { askSource() }
            }
            selBtn = tv("Select", 15f, cGreen, true).apply {
                gravity = Gravity.CENTER; visibility = View.GONE
                setPadding(px(6), 0, px(6), 0)
                setOnClickListener { selecting = !selecting; picked.clear(); showFiles() }
            }
            addView(selBtn, LinearLayout.LayoutParams(-2, px(44)))
            gearBtn = tv("\u2699", 22f, cGreen, true).apply {
                gravity = Gravity.CENTER; visibility = View.GONE
                contentDescription = "Vault settings"
                setOnClickListener { vaultSettings() }
            }
            addView(gearBtn, LinearLayout.LayoutParams(px(40), px(44)))
            addView(addBtn, LinearLayout.LayoutParams(px(44), px(44)))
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
        AppUpdater.check(this)
        afterSettings?.let { m -> afterSettings = null; picking = false; content.post { sendDelete(m) } }
        License.watch(this)
    }

    override fun onPause() {
        License.unwatch()
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        // the fingerprint window itself can hide this screen on some phones: that must not lock it again
        if (authBusy || isChangingConfigurations || playing || picking) return
        clearPlayCopies()
        // leaving the app locks the vault; the lock screen is drawn when the person comes back
        unlocked = false
        relock = true
        if (changing) { changing = false; verifyingOld = false; resetting = false; firstPin = null }
        selecting = false; picked.clear()
    }

    override fun onStart() {
        super.onStart()
        if (relock && !unlocked) { relock = false; lockScreen() }
    }

    private var authBusy = false
    private var relock = false

    private var playing = false
    override fun onRestart() { super.onRestart(); playing = false; clearPlayCopies() }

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
                setStroke(px(if (i == n) 2 else 1), if (i == n) cGreen else Color.parseColor("#C9C4B6"))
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
        drawDots(entered.length, 6)
        if (setting) {
            if (entered.length < 6) return
            val p = entered
            content.postDelayed({
                if (firstPin == null) {
                    firstPin = p; entered = ""; lockTitle.text = "Enter it again"; drawDots(0, 6)
                } else if (firstPin == p) {
                    if (resetting) Vault.resetPin(this, p) else Vault.setPin(this, p)
                    if (changing) { changing = false; toast("Passcode changed") }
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
            Vault.setFails(this, 0)
            if (verifyingOld) {
                // changing the passcode: the old one was right, now the new one
                verifyingOld = false; entered = ""; resetting = true; firstPin = null
                content.postDelayed({ lockScreen() }, 120)
                return
            }
            entered = ""; unlocked = true; content.postDelayed({ showFiles() }, 120)
        } else if (Vault.pinLen(this) > 0 || entered.length >= 6) {
            content.postDelayed({ entered = ""; shake(); drawDots(0, 6); wrongPasscode() }, 150)
        }
    }

    /**
     * A wrong passcode. The count is kept on the phone (closing the app does not reset it). The last 2 tries
     * show a warning; the 5th wrong passcode erases everything in the vault.
     */
    private fun wrongPasscode() {
        val n = Vault.fails(this) + 1
        Vault.setFails(this, n)
        val left = Vault.MAX_TRIES - n
        if (left <= 0) {
            Vault.erase(this)
            resetting = false; verifyingOld = false; changing = false; firstPin = null
            android.app.AlertDialog.Builder(this)
                .setTitle("Vault erased")
                .setMessage("The passcode was entered wrong ${Vault.MAX_TRIES} times. Under Vidro's security policy, everything in the vault was deleted to protect your private files.")
                .setPositiveButton("OK") { _, _ -> lockScreen() }
                .setCancelable(false)
                .show()
            return
        }
        lockTitle.text = "Wrong passcode \u2022 $left " + (if (left == 1) "try" else "tries") + " left"
        if (left <= 2) {
            android.app.AlertDialog.Builder(this)
                .setTitle(if (left == 1) "Last try" else "Warning")
                .setMessage(if (left == 1) "Security policy: one more wrong passcode deletes everything in the vault for good."
                    else "$left tries left. Security policy: after ${Vault.MAX_TRIES} wrong passcodes, everything in the vault is deleted for good.")
                .setPositiveButton("OK", null)
                .show()
        }
    }

    private fun topTools(on: Boolean) {
        if (!::addBtn.isInitialized) return
        val v = if (on) View.VISIBLE else View.GONE
        addBtn.visibility = v; selBtn.visibility = v; gearBtn.visibility = v
        addBtn.setTextColor(cGreen); selBtn.setTextColor(cGreen); gearBtn.setTextColor(cGreen)
        selBtn.text = if (selecting) "Done" else "Select"
    }

    private fun lockScreen() {
        topTools(false)
        if (unlocked) { showFiles(); return }
        entered = ""
        content.removeAllViews()
        content.gravity = Gravity.CENTER_HORIZONTAL
        val setting = !Vault.hasPin(this) || resetting
        content.addView(ImageView(this).apply { setImageResource(R.drawable.ic_lock); setColorFilter(cGreen) },
            LinearLayout.LayoutParams(px(34), px(34)).apply { topMargin = px(30); bottomMargin = px(12) })
        lockTitle = tv(if (verifyingOld) "Enter your current passcode" else if (resetting) "Set a new 6-digit passcode" else if (setting) "Set a 6-digit passcode" else "Enter passcode", 18f, cText, true)
        if (!setting && Vault.fails(this) > 0) {
            val left = Vault.MAX_TRIES - Vault.fails(this)
            lockTitle.text = lockTitle.text.toString() + " \u2022 $left " + (if (left == 1) "try" else "tries") + " left"
        }
        content.addView(lockTitle)
        if (setting) content.addView(tv("If you forget it, the vault cannot be opened.", 12f, cSub).apply { setPadding(0, px(4), 0, 0) })
        val dotRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER }
        dots.clear()
        repeat(6) {
            val v = TextView(this).apply { gravity = Gravity.CENTER; textSize = 16f; setTextColor(cText) }
            dots.add(v)
            dotRow.addView(v, LinearLayout.LayoutParams(px(42), px(50)).apply { setMargins(px(4), 0, px(4), 0) })
        }
        content.addView(dotRow, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(22); bottomMargin = px(36) })
        drawDots(0, 6)

        val size = px(74)
        fun key(label: String, onTap: () -> Unit) = TextView(this).apply {
            text = label; textSize = 28f; gravity = Gravity.CENTER; setTextColor(cText)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cChip) }
            setOnClickListener { onTap() }
        }
        fun digit(d: String) = key(d) { if (entered.length < 6) { entered += d; onDigits() } }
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
        if (changing) {
            content.addView(tv("Cancel", 14f, cGreen, true).apply {
                gravity = Gravity.CENTER; setPadding(0, px(22), 0, px(10))
                setOnClickListener { changing = false; verifyingOld = false; resetting = false; firstPin = null; unlocked = true; showFiles() }
            }, LinearLayout.LayoutParams(-1, -2))
            return
        }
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

    private fun picker(start: String, onPick: (String) -> Unit) = tv(start + "  \u25BE", 15f, cText, true).apply {
        background = shape(cChip, 12); setPadding(px(14), px(12), px(14), px(12))
        setOnClickListener {
            android.app.AlertDialog.Builder(this@VaultActivity).setTitle("Choose a question")
                .setItems(Vault.questions.toTypedArray()) { _, i -> text = Vault.questions[i] + "  \u25BE"; onPick(Vault.questions[i]) }
                .show()
        }
    }

    /** Right after the first passcode: two questions (and a hint) so a forgotten passcode can be reset. */
    private fun recoverySetup() {
        content.removeAllViews()
        content.gravity = Gravity.NO_GRAVITY
        var q1 = Vault.questions[0]; var q2 = Vault.questions[1]
        content.addView(tv("If you forget your passcode", 20f, cText, true).apply { setPadding(0, px(16), 0, px(4)) })
        content.addView(tv("Answer two questions only you know. They let you set a new passcode later. Your files stay.", 13f, cSub).apply { setPadding(0, 0, 0, px(16)) })
        val a1 = field("Answer"); val a2 = field("Answer")
        content.addView(picker(q1) { q1 = it }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(6) })
        content.addView(a1, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        content.addView(picker(q2) { q2 = it }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(6) })
        content.addView(a2, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        content.addView(tv("Hint (not required)", 14f, cText, true).apply { setPadding(px(2), 0, 0, px(6)) })
        val hint = field("Something that helps you remember the passcode")
        content.addView(hint, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(20) })
        content.addView(btn("Create vault", true) {
            when {
                q1 == q2 -> toast("Choose two different questions")
                a1.text.trim().length < 2 || a2.text.trim().length < 2 -> toast("Fill in both answers")
                else -> {
                    Vault.setRecovery(this, q1, a1.text.toString(), q2, a2.text.toString(), hint.text.toString())
                    toast(if (unlocked) "Saved" else "Vault created")
                    showFiles()
                }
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
        content.addView(tv("Forgot passcode", 20f, cText, true).apply { setPadding(0, px(16), 0, px(12)) })
        val h = Vault.hint(this)
        if (h.isNotEmpty()) {
            content.addView(tv("Your hint", 13f, cSub).apply { setPadding(px(2), 0, 0, px(4)) })
            content.addView(tv(h, 16f, cText, true).apply { background = shape(cCard, 12); setPadding(px(14), px(12), px(14), px(12)) },
                LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        }
        content.addView(tv("Answer your questions to set a new passcode. Your files stay.", 13f, cSub).apply { setPadding(0, 0, 0, px(12)) })
        val a1 = field("Answer"); val a2 = field("Answer")
        content.addView(tv(qs[0], 14f, cText, true).apply { setPadding(px(2), 0, 0, px(6)) })
        content.addView(a1, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
        content.addView(tv(qs[1], 14f, cText, true).apply { setPadding(px(2), 0, 0, px(6)) })
        content.addView(a2, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(18) })
        content.addView(btn("Set a new passcode", true) {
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
                    Vault.setFails(this@VaultActivity, 0)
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
            background = shape(Color.parseColor("#E9E5DA"), if (big) 16 else 8)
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
            if (selecting) {
                val on = picked.contains(file.absolutePath)
                if (on) foreground = GradientDrawable().apply { setColor(Color.parseColor("#55000000")); setStroke(px(3), cGreen); cornerRadius = px(if (big) 16 else 8).toFloat() }
                addView(tv(if (on) "\u2713" else "", 13f, Color.WHITE, true).apply {
                    gravity = Gravity.CENTER
                    background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(if (on) cGreen else Color.parseColor("#66000000")); setStroke(px(2), Color.WHITE) }
                }, FrameLayout.LayoutParams(px(24), px(24), Gravity.TOP or Gravity.END).apply { setMargins(0, px(6), px(6), 0) })
            }
            setOnLongClickListener { if (!selecting) { selecting = true; picked.clear(); picked.add(file.absolutePath); showFiles() }; true }
            setOnClickListener {
                if (selecting) {
                    if (!picked.remove(file.absolutePath)) picked.add(file.absolutePath)
                    showFiles()
                } else actions(file)
            }
            loadThumb(file, iv, dur)
        }
    }

    private lateinit var selBtn: TextView
    private lateinit var gearBtn: TextView
    private var selecting = false
    private val picked = LinkedHashSet<String>()
    private var changing = false
    private var verifyingOld = false

    private fun pickedFiles() = picked.map { File(it) }.filter { it.exists() }

    private fun moveOutPicked() {
        val list = pickedFiles()
        if (list.isEmpty()) return
        toast("Moving ${list.size}...")
        thread {
            var n = 0
            for (f in list) if (restoreOne(f)) n++
            runOnUiThread { picked.clear(); selecting = false; toast("Moved $n to Downloads/VideoSaver"); showFiles() }
        }
    }

    private fun deletePicked() {
        val list = pickedFiles()
        if (list.isEmpty()) return
        android.app.AlertDialog.Builder(this).setTitle("Delete ${list.size} for good?")
            .setPositiveButton("Delete") { _, _ -> list.forEach { it.delete() }; picked.clear(); selecting = false; showFiles() }
            .setNegativeButton("Cancel", null).show()
    }

    /** Vault settings: passcode, recovery questions, colour. */
    private fun vaultSettings() {
        val colours = listOf("Green" to "#0F9D6E", "Blue" to "#0A84FF", "Purple" to "#BF5AF2", "Pink" to "#FF375F", "Orange" to "#FF9F0A", "Teal" to "#40C8E0")
        android.app.AlertDialog.Builder(this).setTitle("Vault settings")
            .setItems(arrayOf("Change passcode", "Change recovery questions", "Vault colour")) { _, w ->
                when (w) {
                    0 -> { changing = true; verifyingOld = true; resetting = false; firstPin = null; unlocked = false; lockScreen() }
                    1 -> recoverySetup()
                    else -> android.app.AlertDialog.Builder(this).setTitle("Vault colour")
                        .setItems(colours.map { it.first }.toTypedArray()) { _, c ->
                            accent = Color.parseColor(colours[c].second)
                            getSharedPreferences("vault", MODE_PRIVATE).edit().putInt("color", accent).apply()
                            showFiles()
                        }.show()
                }
            }.show()
    }

    private fun showFiles() {
        migrate()
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        topTools(true)
        content.removeAllViews()
        content.gravity = Gravity.NO_GRAVITY
        val files = Vault.dir(this).listFiles()?.filter { it.isFile && !it.name.endsWith(".enc_tmp") }?.sortedByDescending { it.lastModified() } ?: emptyList()
        if (files.isEmpty()) {
            content.addView(tv("Your vault is empty", 18f, cText, true).apply { setPadding(0, px(30), 0, px(8)) })
            content.addView(tv("Add photos and videos here. They are hidden from the gallery and locked with your passcode.", 14f, cSub).apply { setPadding(0, 0, 0, px(18)) })
            content.addView(btn("Add from Vidro downloads", true) { pickDownloads() }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            content.addView(btn("Add from gallery", false) { pickFiles(gallery = true) }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            content.addView(btn("Add from files", false) { pickFiles(gallery = false) }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
            content.addView(tv("You can also hold a video in Downloads and tap the lock icon.", 13f, cSub))
            return
        }
        if (selecting) {
            picked.retainAll(files.map { it.absolutePath }.toSet())
            content.addView(LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                background = shape(cCard, 14); setPadding(px(12), px(8), px(8), px(8))
                addView(tv(if (picked.isEmpty()) "Tap to select" else "${picked.size} selected", 15f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
                addView(tv(if (picked.size == files.size) "None" else "All", 14f, cGreen, true).apply {
                    setPadding(px(10), px(6), px(10), px(6))
                    setOnClickListener { if (picked.size == files.size) picked.clear() else picked.addAll(files.map { it.absolutePath }); showFiles() }
                })
                addView(tv("Move out", 14f, cGreen, true).apply { setPadding(px(10), px(6), px(10), px(6)); setOnClickListener { moveOutPicked() } })
                addView(tv("Delete", 14f, Color.parseColor("#C0392B"), true).apply { setPadding(px(10), px(6), px(6), px(6)); setOnClickListener { deletePicked() } })
            }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(12) })
        } else content.addView(tv("${files.size} files \u2022 " + sizeText(files.sumOf { it.length() }), 13f, cSub).apply { setPadding(px(2), 0, 0, px(10)) })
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
                        r.setDataSource(VaultCrypto.Source(this, file))
                        val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                        if (ms > 0) { val sec = ms / 1000; d = "%d:%02d".format(sec / 60, sec % 60) }
                        if (m.startsWith("video/")) bmp = r.getFrameAtTime(1_000_000)
                    } finally { try { r.release() } catch (e: Exception) { } }
                } else if (m.startsWith("image/")) {
                    val o = android.graphics.BitmapFactory.Options().apply { inSampleSize = 4 }
                    bmp = VaultCrypto.open(this, file).use { android.graphics.BitmapFactory.decodeStream(it, null, o) }
                }
            } catch (e: Throwable) { }   // Throwable: also OutOfMemoryError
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
        // the file is encrypted: a plain copy is made in the app's own cache for the player and removed afterwards
        toast("Opening...")
        thread {
            val out = File(playDir(), file.name)
            val ok = try { out.outputStream().use { o -> VaultCrypto.decryptTo(this, file, o) }; true } catch (e: Exception) { out.delete(); false }
            runOnUiThread {
                if (!ok) { toast("Could not open the file"); return@runOnUiThread }
                playing = true
                startActivity(Intent(this, PlayerActivity::class.java)
                    .putExtra("uri", Uri.fromFile(out).toString()).putExtra("name", file.name).putExtra("mime", m))
            }
        }
    }

    private fun playDir() = File(cacheDir, "vplay").apply { mkdirs() }
    private fun clearPlayCopies() { try { File(cacheDir, "vplay").deleteRecursively() } catch (e: Exception) { } }

    @Volatile private var migrated = false

    /** Files saved before encryption existed are encrypted once, in the background. */
    private fun migrate() {
        if (migrated) return
        migrated = true
        thread {
            Vault.dir(this).listFiles()?.filter { it.isFile && !it.name.endsWith(".enc_tmp") }?.forEach { VaultCrypto.encryptInPlace(this, it) }
        }
    }

    private fun restoreOne(file: File): Boolean = try {
        val v = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, file.name)
            put(MediaStore.Downloads.MIME_TYPE, Vault.mime(file))
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver")
        }
        val dst = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: throw Exception()
        try { contentResolver.openOutputStream(dst)!!.use { o -> VaultCrypto.decryptTo(this, file, o) } }
        catch (e: Exception) { try { contentResolver.delete(dst, null, null) } catch (x: Exception) { }; throw e }
        file.delete()
        true
    } catch (e: Exception) { false }

    private fun restore(file: File) {
        thread {
            val ok = restoreOne(file)
            runOnUiThread { toast(if (ok) "Moved to Downloads/VideoSaver" else "Could not move"); showFiles() }
        }
    }

    private lateinit var addBtn: TextView
    private var picking = false
    private var lastImported: List<Uri> = emptyList()

    /** Files saved by Vidro (Downloads/VideoSaver): pick some, they move into the vault. */
    private fun pickDownloads() {
        val items = ArrayList<Pair<Uri, String>>()
        try {
            contentResolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME, MediaStore.Downloads.MIME_TYPE),
                MediaStore.Downloads.RELATIVE_PATH + " LIKE ?", arrayOf("%Download/VideoSaver%"),
                MediaStore.Downloads.DATE_ADDED + " DESC")?.use { c ->
                while (c.moveToNext()) {
                    val mime = c.getString(2) ?: ""
                    if (!(mime.startsWith("video/") || mime.startsWith("audio/") || mime.startsWith("image/"))) continue
                    items.add(android.content.ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, c.getLong(0)) to (c.getString(1) ?: "file"))
                }
            }
        } catch (e: Exception) { }
        if (items.isEmpty()) { toast("No Vidro downloads found"); return }
        val checked = BooleanArray(items.size)
        val dlg = android.app.AlertDialog.Builder(this).setTitle("Move to vault")
            .setMultiChoiceItems(items.map { it.second }.toTypedArray(), checked) { _, w, on -> checked[w] = on }
            .setNeutralButton("Select all", null)
            .setPositiveButton("Move") { _, _ ->
                val pick = items.filterIndexed { i, _ -> checked[i] }
                if (pick.isEmpty()) return@setPositiveButton
                toast("Moving ${pick.size}...")
                thread {
                    var n = 0
                    for ((u, name) in pick) if (Vault.add(this, u, name)) {
                        try { contentResolver.delete(u, null, null) } catch (e: Exception) { }
                        n++
                    }
                    runOnUiThread { toast("Moved $n to vault"); showFiles() }
                }
            }
            .setNegativeButton("Cancel", null)
            .create()
        dlg.show()
        // "Select all" / "Clear all" ticks every file without closing the dialog
        dlg.getButton(android.app.AlertDialog.BUTTON_NEUTRAL).setOnClickListener { b ->
            val all = checked.any { !it }
            for (i in checked.indices) { checked[i] = all; dlg.listView.setItemChecked(i, all) }
            (b as android.widget.Button).text = if (all) "Clear all" else "Select all"
        }
    }

    /** "+" button: Vidro downloads, gallery or files. */
    private fun askSource() {
        android.app.AlertDialog.Builder(this).setTitle("Add to vault")
            .setItems(arrayOf("From Vidro downloads", "From gallery", "From files")) { _, w ->
                if (w == 0) pickDownloads() else pickFiles(gallery = w == 1)
            }
            .show()
    }

    @Suppress("DEPRECATION")
    private fun pickFiles(gallery: Boolean = false) {
        val i = if (gallery && android.os.Build.VERSION.SDK_INT >= 33) {
            Intent(MediaStore.ACTION_PICK_IMAGES).putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, MediaStore.getPickImagesMaxLimit())
        } else if (gallery) {
            Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            }
        } else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*", "audio/*"))
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        picking = true
        try { startActivityForResult(i, 91) } catch (e: Exception) { picking = false; toast("No file picker on this phone") }
    }

    private fun nameOf(u: Uri): String {
        try {
            contentResolver.query(u, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0)?.let { if (it.isNotBlank()) return it }
            }
        } catch (e: Exception) { }
        return "file_" + System.currentTimeMillis()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 92) {
            picking = false
            if (resultCode == RESULT_OK) toast("Removed from gallery")
            return
        }
        if (requestCode != 91) return
        picking = false
        if (resultCode != RESULT_OK || data == null) return
        val uris = ArrayList<Uri>()
        data.clipData?.let { cd -> for (k in 0 until cd.itemCount) uris.add(cd.getItemAt(k).uri) }
        if (uris.isEmpty()) data.data?.let { uris.add(it) }
        if (uris.isEmpty()) return
        toast("Adding ${uris.size}...")
        thread {
            val done = ArrayList<Picked>()
            for (u in uris) {
                val p = picked(u)
                if (Vault.add(this, u, p.name)) done.add(p)
            }
            runOnUiThread {
                lastImported = done.map { it.uri }
                showFiles()
                if (done.isEmpty()) { toast("Could not add the files"); return@runOnUiThread }
                darkConfirm("Added ${done.size} to vault", "Delete the originals from your gallery too, so they are only in the vault?",
                    "Delete originals", "Keep") { deleteOriginals(done) }
            }
        }
    }

    private class Picked(val uri: Uri, val name: String, val size: Long)

    private fun picked(u: Uri): Picked {
        var name = ""; var size = -1L
        try {
            contentResolver.query(u, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME, android.provider.OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) { name = c.getString(0) ?: ""; size = if (c.isNull(1)) -1L else c.getLong(1) }
            }
        } catch (e: Exception) { }
        return Picked(u, name.ifBlank { "file_" + System.currentTimeMillis() }, size)
    }

    private var toDelete: List<Picked> = emptyList()
    private var permAsked = false

    private fun mediaPerms(): Array<String> = if (android.os.Build.VERSION.SDK_INT >= 33)
        arrayOf(android.Manifest.permission.READ_MEDIA_IMAGES, android.Manifest.permission.READ_MEDIA_VIDEO, android.Manifest.permission.READ_MEDIA_AUDIO)
    else arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE)

    /**
     * The gallery's own entry for each picked file. Gallery / file pickers hand over a copy link that cannot be deleted,
     * so the same file (same name and size) is looked up in the phone's media list.
     */
    private fun galleryUris(list: List<Picked>): List<Uri> {
        val out = LinkedHashSet<Uri>()
        val files = MediaStore.Files.getContentUri("external")
        fun byType(mime: String, id: Long): Uri = android.content.ContentUris.withAppendedId(when {
            mime.startsWith("video/") -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            mime.startsWith("audio/") -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            else -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }, id)
        fun query(sel: String, args: Array<String>): List<Uri> {
            val r = ArrayList<Uri>()
            try {
                contentResolver.query(files, arrayOf(MediaStore.Files.FileColumns._ID, MediaStore.Files.FileColumns.MIME_TYPE), sel, args, null)?.use { c ->
                    while (c.moveToNext()) r.add(byType(c.getString(1) ?: "", c.getLong(0)))
                }
            } catch (e: Exception) { }
            return r
        }
        for (p in list) {
            val u = p.uri
            val path = u.path.orEmpty()
            // 1) already the gallery's own link
            if (u.authority == "media" && !path.contains("picker")) { out.add(u); continue }
            // 2) a document link Android can turn into the gallery link
            val direct = try { MediaStore.getMediaUri(this, u) } catch (e: Exception) { null }
            if (direct != null) { out.add(direct); continue }
            // 3) Google Photos and some galleries keep the gallery link inside their own link
            val dec = Uri.decode(Uri.decode(u.toString()))
            val inner = Regex("content://media/external[^/]*/(images|video|audio)/media/(\\d+)").find(dec)
            if (inner != null) {
                val type = inner.groupValues[1]
                out.add(byType(if (type == "video") "video/" else if (type == "audio") "audio/" else "image/", inner.groupValues[2].toLong()))
                continue
            }
            // 4) Android's photo picker: the last part of its link is the gallery number of the file
            if (path.contains("picker")) {
                val id = u.lastPathSegment?.toLongOrNull()
                if (id != null) { out.add(byType(contentResolver.getType(u) ?: "image/", id)); continue }
            }
            // 5) same name (and size) in the gallery
            if (p.size > 0) {
                val hit = query(MediaStore.MediaColumns.DISPLAY_NAME + "=? AND " + MediaStore.MediaColumns.SIZE + "=?", arrayOf(p.name, p.size.toString()))
                if (hit.isNotEmpty()) { out.addAll(hit); continue }
            }
            val byName = query(MediaStore.MediaColumns.DISPLAY_NAME + "=?", arrayOf(p.name))
            if (byName.size == 1) out.addAll(byName)
        }
        return out.toList()
    }

    /** Android asks the person to confirm before an app removes gallery files. */
    private fun deleteOriginals(list: List<Picked>) {
        if (android.os.Build.VERSION.SDK_INT < 30) { toast("Delete them in the gallery."); return }
        // reading the gallery list needs the photos / videos permission once
        val need = mediaPerms().filter { checkSelfPermission(it) != android.content.pm.PackageManager.PERMISSION_GRANTED }
        if (need.isNotEmpty() && !permAsked && list.any { it.uri.authority != "media" || it.uri.path.orEmpty().contains("picker") }) {
            permAsked = true
            toDelete = list
            picking = true
            requestPermissions(need.toTypedArray(), 94)
            return
        }
        val media = galleryUris(list)
        if (media.isEmpty()) { toast("Could not find them in the gallery. Delete them there."); return }
        // "Media management" lets Vidro remove the originals with no question each time (asked once)
        if (android.os.Build.VERSION.SDK_INT >= 31 && !MediaStore.canManageMedia(this) &&
            !getSharedPreferences("vault", MODE_PRIVATE).getBoolean("asked_manage", false)) {
            getSharedPreferences("vault", MODE_PRIVATE).edit().putBoolean("asked_manage", true).apply()
            android.app.AlertDialog.Builder(this)
                .setTitle("Delete without asking every time?")
                .setMessage("Turn on \"Allow media management\" for Vidro. Then moving files to the vault removes them from the gallery straight away.")
                .setPositiveButton("Turn on") { _, _ ->
                    afterSettings = media
                    picking = true
                    try {
                        startActivity(Intent(android.provider.Settings.ACTION_REQUEST_MANAGE_MEDIA, Uri.parse("package:$packageName")))
                    } catch (e: Exception) { picking = false; afterSettings = null; sendDelete(media) }
                }
                .setNegativeButton("Not now") { _, _ -> sendDelete(media) }
                .setCancelable(false)
                .show()
            return
        }
        sendDelete(media)
    }

    private var afterSettings: List<Uri>? = null

    private fun sendDelete(media0: List<Uri>) {
        // keep only links the phone really has (a guessed link that does not exist would stop the whole request)
        val media = media0.filter { m -> try { contentResolver.query(m, arrayOf(MediaStore.MediaColumns._ID), null, null, null)?.use { it.count > 0 } ?: true } catch (e: SecurityException) { true } catch (e: Exception) { false } }
        if (media.isEmpty()) { toast("Could not find them in the gallery. Delete them there."); return }
        try {
            val pi = MediaStore.createDeleteRequest(contentResolver, media)
            picking = true
            startIntentSenderForResult(pi.intentSender, 92, null, 0, 0, 0)
        } catch (e: Exception) {
            picking = false
            toast("Could not delete. Delete them in the gallery.")
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 94) return
        picking = false
        val list = toDelete
        toDelete = emptyList()
        if (grantResults.isNotEmpty() && grantResults.any { it == android.content.pm.PackageManager.PERMISSION_GRANTED }) {
            // asked once; deleteOriginals goes straight on now
            deleteOriginals(list)
        } else {
            // no read permission: the picked links can still lead to the gallery files
            val media = galleryUris(list)
            if (media.isEmpty()) toast("Allow photos and videos so Vidro can remove them from the gallery") else sendDelete(media)
        }
    }
}
