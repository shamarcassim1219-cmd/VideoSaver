package com.shamar.videosaver

import android.annotation.SuppressLint
import android.app.AlertDialog
import android.content.ContentValues
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.text.InputType
import android.view.Gravity
import android.view.inputmethod.EditorInfo
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

data class Video(val url: String, val referer: String)

class MainActivity : AppCompatActivity() {
    private lateinit var web: WebView
    private lateinit var urlBox: EditText
    private lateinit var dlBtn: Button
    private lateinit var status: TextView
    private val found = CopyOnWriteArrayList<Video>()
    @Volatile private var pageUrl = ""
    private var ua = ""

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        web = WebView(this)
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.mediaPlaybackRequiresUserGesture = false
        ua = web.settings.userAgentString
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)

        web.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                pageUrl = url ?: ""
                found.clear()
                dlBtn.text = "⬇ බාගන්න (0)"
                urlBox.setText(url)
            }

            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?
            ): WebResourceResponse? {
                val r = request ?: return null
                val u = r.url.toString()
                val p = u.substringBefore("?").lowercase()
                if (p.endsWith(".mp4") || p.endsWith(".m3u8") || p.endsWith(".webm")) {
                    if (found.none { it.url == u }) {
                        val ref = r.requestHeaders["Referer"] ?: pageUrl
                        found.add(Video(u, ref))
                        runOnUiThread { dlBtn.text = "⬇ බාගන්න (${found.size})" }
                    }
                }
                return null
            }
        }

        val back = Button(this).apply {
            text = "◀"
            setOnClickListener { if (web.canGoBack()) web.goBack() }
        }
        urlBox = EditText(this).apply {
            hint = "ලින්ක් එක හෝ සෙවුම"
            isSingleLine = true
            inputType = InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setOnEditorActionListener { _, _, _ -> go(); true }
        }
        val goBtn = Button(this).apply {
            text = "යන්න"
            setOnClickListener { go() }
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(back)
            addView(urlBox, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(goBtn)
        }

        dlBtn = Button(this).apply {
            text = "⬇ බාගන්න (0)"
            setOnClickListener { showList() }
        }
        status = TextView(this).apply { gravity = Gravity.CENTER }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(web, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(status, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(dlBtn, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        setContentView(root)

        web.loadUrl("https://www.google.com")
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (web.canGoBack()) web.goBack() else super.onBackPressed()
    }

    private fun go() {
        val t = urlBox.text.toString().trim()
        if (t.isEmpty()) return
        val target = if (t.startsWith("http://") || t.startsWith("https://")) t
        else if (t.contains(".") && !t.contains(" ")) "https://$t"
        else "https://www.google.com/search?q=" + Uri.encode(t)
        web.loadUrl(target)
    }

    private fun toast(m: String) = Toast.makeText(this, m, Toast.LENGTH_LONG).show()
    private fun ui(f: () -> Unit) = runOnUiThread { f() }
    private fun isHls(v: Video) = v.url.substringBefore("?").lowercase().endsWith(".m3u8")

    private fun showList() {
        val snap = found.toList()
        if (snap.isEmpty()) {
            toast("තවම වීඩියෝ ලින්ක් අහුවුණේ නැහැ. වීඩියෝව ප්ලේ කරන්න.")
            return
        }
        val items = snap.map { v ->
            val type = if (isHls(v)) "M3U8" else "MP4"
            type + " • " + (Uri.parse(v.url).lastPathSegment ?: v.url).take(40)
        }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle("බාගන්න ඕන එක තෝරන්න")
            .setItems(items) { _, i -> startDownload(snap[i]) }
            .show()
    }

    private fun startDownload(v: Video) {
        toast("බාගැනීම ආරම්භ විය...")
        thread {
            try {
                if (isHls(v)) downloadHls(v) else downloadDirect(v)
                ui {
                    status.text = ""
                    toast("සාර්ථකයි! Downloads/VideoSaver ෆෝල්ඩරයේ තියෙනවා")
                }
            } catch (e: Exception) {
                ui {
                    status.text = ""
                    toast("අසාර්ථකයි: ${e.message}")
                }
            }
        }
    }

    private fun open(url: String, referer: String): HttpURLConnection {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 15000
        c.readTimeout = 30000
        c.instanceFollowRedirects = true
        c.setRequestProperty("User-Agent", ua)
        if (referer.isNotEmpty()) c.setRequestProperty("Referer", referer)
        CookieManager.getInstance().getCookie(url)?.let { c.setRequestProperty("Cookie", it) }
        return c
    }

    private fun createOut(ext: String, mime: String): OutputStream {
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, "video_${System.currentTimeMillis()}.$ext")
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver")
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw Exception("ෆයිල් එක හදන්න බැරි වුණා")
        return contentResolver.openOutputStream(uri) ?: throw Exception("ෆයිල් එක ඇරගන්න බැරි වුණා")
    }

    private fun pipe(url: String, ref: String, out: OutputStream, label: String? = null) {
        val c = open(url, ref)
        if (c.responseCode !in 200..299) throw Exception("HTTP ${c.responseCode}")
        c.inputStream.use { inp ->
            val buf = ByteArray(64 * 1024)
            var total = 0L
            var lastMb = -1L
            var n = inp.read(buf)
            while (n >= 0) {
                out.write(buf, 0, n)
                total += n
                val mb = total / 1048576
                if (label != null && mb != lastMb) {
                    lastMb = mb
                    ui { status.text = "$label $mb MB" }
                }
                n = inp.read(buf)
            }
        }
    }

    private fun downloadDirect(v: Video) {
        val ext = if (v.url.substringBefore("?").lowercase().endsWith(".webm")) "webm" else "mp4"
        createOut(ext, "video/$ext").use { out ->
            pipe(v.url, v.referer, out, "බාගනිමින්...")
        }
    }

    private fun fetchText(url: String, ref: String): String {
        val c = open(url, ref)
        if (c.responseCode !in 200..299) throw Exception("HTTP ${c.responseCode}")
        return c.inputStream.bufferedReader().use { it.readText() }
    }

    private fun resolve(base: String, ref: String): String = URL(URL(base), ref).toString()

    private fun downloadHls(v: Video) {
        var plUrl = v.url
        var text = fetchText(plUrl, v.referer)

        if (text.contains("#EXT-X-STREAM-INF")) {
            val lines = text.lines()
            var best = -1L
            var bestUrl = ""
            for (i in lines.indices) {
                if (lines[i].startsWith("#EXT-X-STREAM-INF")) {
                    val bw = Regex("BANDWIDTH=(\\d+)").find(lines[i])?.groupValues?.get(1)?.toLong() ?: 0L
                    val next = lines.drop(i + 1).firstOrNull { it.isNotBlank() && !it.startsWith("#") }
                    if (next != null && bw > best) {
                        best = bw
                        bestUrl = next.trim()
                    }
                }
            }
            if (bestUrl.isEmpty()) throw Exception("playlist එක හොයාගන්න බැරි වුණා")
            plUrl = resolve(plUrl, bestUrl)
            text = fetchText(plUrl, v.referer)
        }

        if (text.lines().any { it.startsWith("#EXT-X-KEY") && !it.contains("METHOD=NONE") }) {
            throw Exception("මේ වීඩියෝව encrypted, සහාය නැහැ")
        }

        val segs = text.lines().map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") }
            .map { resolve(plUrl, it) }
        if (segs.isEmpty()) throw Exception("වීඩියෝ කෑලි හොයාගන්න බැරි වුණා")

        val mapUri = Regex("#EXT-X-MAP:.*URI=\"([^\"]+)\"").find(text)?.groupValues?.get(1)
        val ext = if (mapUri != null) "mp4" else "ts"
        val mime = if (mapUri != null) "video/mp4" else "video/mp2t"

        createOut(ext, mime).use { out ->
            if (mapUri != null) pipe(resolve(plUrl, mapUri), v.referer, out)
            segs.forEachIndexed { idx, s ->
                pipe(s, v.referer, out)
                ui { status.text = "කෑලි ${idx + 1} / ${segs.size}" }
            }
        }
    }
}
