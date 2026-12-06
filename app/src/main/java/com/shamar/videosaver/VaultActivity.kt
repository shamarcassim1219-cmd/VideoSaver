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
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.MimeTypeMap
import android.widget.EditText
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
    fun setPin(c: Context, pin: String) {
        val salt = java.util.UUID.randomUUID().toString()
        prefs(c).edit().putString("salt", salt).putString("pin", hash(salt, pin)).apply()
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
        // leaving the app locks the vault again (but not while a video from the vault is playing)
        if (!isChangingConfigurations && !playing) { unlocked = false; lockScreen() }
    }

    private var playing = false
    override fun onRestart() { super.onRestart(); playing = false }

    private fun pinBox() = EditText(this).apply {
        inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
        textSize = 22f
        gravity = Gravity.CENTER
        letterSpacing = 0.4f
        setTextColor(cText)
        setHintTextColor(cSub)
        hint = "PIN"
        background = shape(cCard, 14)
        setPadding(px(14), px(14), px(14), px(14))
        filters = arrayOf(android.text.InputFilter.LengthFilter(8))
    }

    private fun lockScreen() {
        if (unlocked) { showFiles(); return }
        content.removeAllViews()
        content.gravity = Gravity.CENTER_HORIZONTAL
        content.addView(ImageView(this).apply { setImageResource(R.drawable.ic_lock); setColorFilter(cGreen) },
            LinearLayout.LayoutParams(px(48), px(48)).apply { topMargin = px(40); bottomMargin = px(14) })
        if (!Vault.hasPin(this)) {
            content.addView(tv("Set a PIN for your vault", 18f, cText, true))
            content.addView(tv("4 to 8 digits. If you forget it, the files in the vault cannot be opened.", 13f, cSub).apply {
                gravity = Gravity.CENTER; setPadding(0, px(6), 0, px(16))
            })
            val a = pinBox(); val b = pinBox().apply { hint = "Repeat PIN" }
            content.addView(a, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            content.addView(b, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
            content.addView(btn("Save PIN", true) {
                val p = a.text.toString()
                when {
                    p.length < 4 -> toast("PIN must be at least 4 digits")
                    p != b.text.toString() -> toast("The two PINs are not the same")
                    else -> { Vault.setPin(this, p); unlocked = true; showFiles() }
                }
            }, LinearLayout.LayoutParams(-1, -2))
            return
        }
        content.addView(tv("Enter PIN", 18f, cText, true).apply { setPadding(0, 0, 0, px(14)) })
        val box = pinBox()
        content.addView(box, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
        content.addView(btn("Unlock", true) {
            if (Vault.checkPin(this, box.text.toString())) { unlocked = true; showFiles() }
            else { box.setText(""); toast("Wrong PIN") }
        }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
        content.addView(btn("Use fingerprint", false) { fingerprint() }, LinearLayout.LayoutParams(-1, -2))
        fingerprint()
    }

    private fun fingerprint() {
        try {
            val bp = android.hardware.biometrics.BiometricPrompt.Builder(this)
                .setTitle("Unlock vault")
                .setNegativeButton("Use PIN", mainExecutor) { _, _ -> }
                .build()
            bp.authenticate(CancellationSignal(), mainExecutor, object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) {
                    unlocked = true; showFiles()
                }
            })
        } catch (e: Exception) { }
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
        content.addView(tv("${files.size} file(s). Tap to open.", 13f, cSub).apply { setPadding(0, 0, 0, px(10)) })
        val cols = 2
        val w = (resources.displayMetrics.widthPixels - px(28) - px(8)) / cols
        var row: LinearLayout? = null
        files.forEachIndexed { idx, file ->
            if (idx % cols == 0) {
                row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
                content.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
            }
            val iv = ImageView(this).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = shape(cCard, 12)
                clipToOutline = true
            }
            val cell = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                addView(iv, LinearLayout.LayoutParams(w, (w * 0.62f).toInt()))
                addView(tv(file.name, 12f, cText).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(0, px(4), 0, 0) })
                setOnClickListener { actions(file) }
            }
            row!!.addView(cell, LinearLayout.LayoutParams(w, -2).apply { rightMargin = if (idx % cols == 0) px(8) else 0 })
            loadThumb(file, iv)
        }
    }

    private fun loadThumb(file: File, iv: ImageView) {
        val k = file.absolutePath
        if (thumbs.containsKey(k)) { iv.setImageBitmap(thumbs[k]); return }
        thread {
            var bmp: Bitmap? = null
            try {
                val m = Vault.mime(file)
                if (m.startsWith("video/")) {
                    val r = MediaMetadataRetriever()
                    try { r.setDataSource(file.absolutePath); bmp = r.getFrameAtTime(1_000_000) } finally { try { r.release() } catch (e: Exception) { } }
                } else if (m.startsWith("image/")) {
                    val o = android.graphics.BitmapFactory.Options().apply { inSampleSize = 4 }
                    bmp = android.graphics.BitmapFactory.decodeFile(file.absolutePath, o)
                }
            } catch (e: Exception) { }
            runOnUiThread { thumbs[k] = bmp; iv.setImageBitmap(bmp) }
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
