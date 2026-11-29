package com.shamar.videosaver

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.widget.ScrollView
import android.view.View
import android.webkit.WebChromeClient
import android.widget.FrameLayout
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import java.util.concurrent.atomic.AtomicInteger
import android.app.AlertDialog
import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.BitmapFactory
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
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

data class Video(val url: String, val referer: String)

class Dl(val name: String) {
    @Volatile var text: String = "ආරම්භ වෙමින්..."
    @Volatile var state: Int = 0 // 0 = බාගනිමින්, 1 = සම්පූර්ණයි, 2 = අසාර්ථකයි
}

class MainActivity : AppCompatActivity() {
    private lateinit var web: WebView
    private lateinit var urlBox: EditText
    private lateinit var dlBtn: Button
    private lateinit var status: TextView
    private val found = CopyOnWriteArrayList<Video>()
    @Volatile private var pageUrl = ""
    @Volatile private var lowImages = true
    private lateinit var container: FrameLayout
    private var customView: View? = null
    private var customCb: WebChromeClient.CustomViewCallback? = null
    private val active = AtomicInteger(0)
    private val downloads = CopyOnWriteArrayList<Dl>()
    private val adHosts = listOf(
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "exoclick.com", "exosrv.com", "juicyads.com", "trafficjunky.com",
        "trafficjunky.net", "popads.net", "popcash.net", "propellerads.com",
        "adsterra.com", "highperformancegate.com", "adnxs.com", "taboola.com",
        "outbrain.com", "mgid.com", "adcash.com", "clickadu.com",
        "hilltopads.net", "tsyndicate.com", "a-ads.com", "ad-maven.com",
        "pubmatic.com", "rubiconproject.com", "criteo.com",
        "amazon-adsystem.com", "adsrvr.org", "onclickads.net", "realsrv.com"
    )
    private var ua = ""

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        web = WebView(this)
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.mediaPlaybackRequiresUserGesture = false
        web.settings.javaScriptCanOpenWindowsAutomatically = false
        web.webChromeClient = object : WebChromeClient() {
            override fun onShowCustomView(view: View?, callback: WebChromeClient.CustomViewCallback?) {
                val v = view ?: return
                if (customView != null) {
                    callback?.onCustomViewHidden()
                    return
                }
                customView = v
                customCb = callback
                v.setBackgroundColor(Color.BLACK)
                container.addView(v, FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
                requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                val c = WindowInsetsControllerCompat(window, container)
                c.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                c.hide(WindowInsetsCompat.Type.systemBars())
            }

            override fun onHideCustomView() {
                hideCustom()
            }
        }
        ua = web.settings.userAgentString
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)

        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val r = request ?: return false
                val sc = r.url.scheme ?: return false
                if (sc != "http" && sc != "https") return true
                return isAdHost(r.url.host ?: "")
            }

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
                if (isAdHost(r.url.host ?: "")) {
                    return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                }
                val u = r.url.toString()
                val p = u.substringBefore("?").lowercase()
                if (p.endsWith(".mp4") || p.endsWith(".m3u8") || p.endsWith(".webm")) {
                    if (found.none { it.url == u }) {
                        val ref = r.requestHeaders["Referer"] ?: pageUrl
                        found.add(Video(u, ref))
                        runOnUiThread { dlBtn.text = "⬇ බාගන්න (${found.size})" }
                    }
                }
                if (lowImages && r.method == "GET" &&
                    (p.endsWith(".jpg") || p.endsWith(".jpeg") || p.endsWith(".webp"))
                ) {
                    return lowQ(u, r.requestHeaders["Referer"] ?: pageUrl)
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
        val imgBtn = Button(this).apply {
            text = "🖼 අඩු"
            setOnClickListener {
                lowImages = !lowImages
                text = if (lowImages) "🖼 අඩු" else "🖼 සාමාන්‍ය"
                toast(if (lowImages) "පින්තූර අඩු ගුණාත්මකයෙන්. පිටුව refresh කරන්න" else "පින්තූර සාමාන්‍ය ගුණාත්මකයෙන්. පිටුව refresh කරන්න")
            }
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(back)
            addView(urlBox, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(goBtn)
            addView(imgBtn)
        }

        dlBtn = Button(this).apply {
            text = "⬇ බාගන්න (0)"
            setOnClickListener { showList() }
        }
        status = TextView(this).apply { gravity = Gravity.CENTER }

        val listBtn = Button(this).apply {
            text = "📥 බාගැනීම්"
            setOnClickListener { showDownloads() }
        }
        val bottomRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(dlBtn, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(listBtn, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(web, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(status, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(bottomRow, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        container = FrameLayout(this).apply {
            addView(root, FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        setContentView(container)
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }

        web.loadUrl("https://www.google.com")
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (customView != null) hideCustom()
        else if (web.canGoBack()) web.goBack()
        else super.onBackPressed()
    }

    private fun hideCustom() {
        val v = customView ?: return
        container.removeView(v)
        customView = null
        customCb?.onCustomViewHidden()
        customCb = null
        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        WindowInsetsControllerCompat(window, container).show(WindowInsetsCompat.Type.systemBars())
    }

    private fun isAdHost(host: String): Boolean =
        adHosts.any { host == it || host.endsWith(".$it") }

    private fun progress(dl: Dl, t: String) {
        dl.text = t
        refreshStatus()
        getSystemService(NotificationManager::class.java)
            .notify(KeepAliveService.ID, KeepAliveService.build(applicationContext, t, true))
    }

    private fun notifyDone(t: String) {
        getSystemService(NotificationManager::class.java)
            .notify((System.currentTimeMillis() % 100000).toInt() + 10,
                KeepAliveService.build(applicationContext, t, false))
    }

    private fun go() {
        val t = urlBox.text.toString().trim()
        if (t.isEmpty()) return
        val target = if (t.startsWith("http://") || t.startsWith("https://")) t
        else if (t.contains(".") && !t.contains(" ")) "https://$t"
        else "https://www.google.com/search?q=" + Uri.encode(t)
        web.loadUrl(target)
    }

    private fun lowQ(url: String, ref: String): WebResourceResponse? {
        return try {
            val c = open(url, ref)
            if (c.responseCode !in 200..299) return null
            val bytes = c.inputStream.use { it.readBytes() }
            val opts = BitmapFactory.Options().apply { inSampleSize = 2 }
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
            val bos = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.JPEG, 25, bos)
            bmp.recycle()
            WebResourceResponse("image/jpeg", null, ByteArrayInputStream(bos.toByteArray()))
        } catch (e: Exception) {
            null
        }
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

    private fun refreshStatus() {
        ui {
            val n = downloads.count { it.state == 0 }
            status.text = if (n > 0) "⏳ බාගනිමින්: $n" else ""
        }
    }

    private fun render(): String {
        if (downloads.isEmpty()) return "තවම බාගැනීම් නැහැ"
        return downloads.toList().reversed().joinToString("\n\n") {
            val icon = when (it.state) {
                0 -> "⏳"
                1 -> "✅"
                else -> "❌"
            }
            "$icon ${it.name}\n${it.text}"
        }
    }

    private fun showDownloads() {
        val tv = TextView(this).apply {
            setPadding(48, 32, 48, 32)
            textSize = 15f
        }
        val sv = ScrollView(this).apply { addView(tv) }
        val h = Handler(Looper.getMainLooper())
        val tick = object : Runnable {
            override fun run() {
                tv.text = render()
                h.postDelayed(this, 1000)
            }
        }
        val d = AlertDialog.Builder(this)
            .setTitle("බාගැනීම්")
            .setView(sv)
            .setPositiveButton("වසන්න", null)
            .create()
        d.setOnDismissListener { h.removeCallbacks(tick) }
        d.show()
        tick.run()
    }

    private fun startDownload(v: Video) {
        toast("බාගැනීම ආරම්භ විය...")
        val type = if (isHls(v)) "M3U8" else "MP4"
        val dl = Dl(type + " • " + (Uri.parse(v.url).lastPathSegment ?: v.url).take(40))
        downloads.add(dl)
        refreshStatus()
        if (active.getAndIncrement() == 0) {
            startForegroundService(Intent(this, KeepAliveService::class.java))
        }
        thread {
            try {
                if (isHls(v)) downloadHls(v, dl) else downloadDirect(v, dl)
                dl.text = "සම්පූර්ණයි. Downloads/VideoSaver ෆෝල්ඩරයේ"
                dl.state = 1
                notifyDone("බාගැනීම සාර්ථකයි (Downloads/VideoSaver)")
                ui { toast("සාර්ථකයි! Downloads/VideoSaver ෆෝල්ඩරයේ තියෙනවා") }
            } catch (e: Exception) {
                dl.text = "අසාර්ථකයි: ${e.message}"
                dl.state = 2
                notifyDone("බාගැනීම අසාර්ථකයි: ${e.message}")
                ui { toast("අසාර්ථකයි: ${e.message}") }
            } finally {
                refreshStatus()
                if (active.decrementAndGet() == 0) {
                    stopService(Intent(applicationContext, KeepAliveService::class.java))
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

    private fun pipe(url: String, ref: String, out: OutputStream, dl: Dl? = null) {
        val c = open(url, ref)
        if (c.responseCode !in 200..299) throw Exception("HTTP ${c.responseCode}")
        val len = c.contentLengthLong
        c.inputStream.use { inp ->
            val buf = ByteArray(64 * 1024)
            var total = 0L
            var lastMb = -1L
            var n = inp.read(buf)
            while (n >= 0) {
                out.write(buf, 0, n)
                total += n
                val mb = total / 1048576
                if (dl != null && mb != lastMb) {
                    lastMb = mb
                    val t = if (len > 0) "${total * 100 / len}% ($mb / ${len / 1048576} MB)" else "$mb MB"
                    progress(dl, t)
                }
                n = inp.read(buf)
            }
        }
    }

    private fun downloadDirect(v: Video, dl: Dl) {
        val ext = if (v.url.substringBefore("?").lowercase().endsWith(".webm")) "webm" else "mp4"
        createOut(ext, "video/$ext").use { out ->
            pipe(v.url, v.referer, out, dl)
        }
    }

    private fun fetchText(url: String, ref: String): String {
        val c = open(url, ref)
        if (c.responseCode !in 200..299) throw Exception("HTTP ${c.responseCode}")
        return c.inputStream.bufferedReader().use { it.readText() }
    }

    private fun resolve(base: String, ref: String): String = URL(URL(base), ref).toString()

    private fun downloadHls(v: Video, dl: Dl) {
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
                progress(dl, "කෑලි ${idx + 1} / ${segs.size} (${(idx + 1) * 100 / segs.size}%)")
            }
        }
    }
}
