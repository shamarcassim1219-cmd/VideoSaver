package com.shamar.videosaver

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.os.ParcelFileDescriptor
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.content.res.ColorStateList
import android.os.Build
import android.widget.ArrayAdapter
import android.widget.ProgressBar
import android.widget.Spinner
import android.view.ViewGroup
import android.widget.BaseAdapter
import android.widget.ImageView
import android.widget.ListView
import android.os.Handler
import android.os.Looper
import android.widget.ScrollView
import android.view.View
import android.webkit.WebChromeClient
import android.widget.FrameLayout
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.ViewCompat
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
import java.io.File
import java.io.RandomAccessFile
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

/** Writes [n] bytes of [buf] at file position [pos] (safe to call from several threads). */
fun writeFully(ch: FileChannel, buf: ByteArray, n: Int, pos: Long) {
    val bb = ByteBuffer.wrap(buf, 0, n)
    var p = pos
    while (bb.hasRemaining()) p += ch.write(bb, p)
}

data class Video(val url: String, val referer: String)

class VInfo {
    @Volatile var size: Long = -1L     // bytes (estimated for HLS)
    @Volatile var dur: Double = -1.0   // seconds
}

data class Variant(val label: String, val bw: Long, val url: String)

/** One entry of the quality list: kind 0 = HLS quality playlist, 1 = other file found in the page, 2 = the detected video itself. */
class QOpt(val q: String, val kind: Int, val url: String, val height: Int, val bw: Long = 0L) {
    @Volatile var size: Long = -1L
    /** kind 3 = a quality that yt-dlp found for the page. */
    @Volatile var ytFmt: YtDlp.Fmt? = null
}

object Store {
    val downloads = CopyOnWriteArrayList<Dl>()
    /** Only this many downloads run at the same time; the others wait in the queue. */
    val slots = java.util.concurrent.Semaphore(2, true)
}

/** Thrown inside a download when the user cancels it (an Error so ordinary retry code does not swallow it). */
class DlCancelled : Error("Cancelled")

class Dl(val name: String) {
    @Volatile var paused: Boolean = false
    @Volatile var cancelled: Boolean = false

    /** Download loops call this: it blocks while paused and throws when cancelled. */
    fun checkpoint() {
        while (paused && !cancelled) Thread.sleep(200)
        if (cancelled) throw DlCancelled()
    }

    fun pause(p: Boolean) {
        paused = p
        speed = ""
        synchronized(this) { sMs = 0L; ema = 0.0 }
    }

    @Volatile var percent: Int = -1   // -1 = unknown
    @Volatile var thumb: String = ""  // optional thumbnail url
    @Volatile var sub: String = ""    // e.g. selected quality
    @Volatile var text: String = "Starting..."
    @Volatile var state: Int = 0 // 0 = downloading, 1 = completed, 2 = failed
    @Volatile var speed: String = ""  // e.g. "1.2 MB/s"
    @Volatile var base: String = ""   // progress text without the speed
    @Volatile var bytes: Long = 0L    // total bytes downloaded so far
    @Volatile var uri: String = ""    // saved file (content uri), set when the file is created
    @Volatile var fileName: String? = null  // name for the saved file (caption)
    @Volatile var mime: String = "video/*"
    @Volatile var folder: String = ""  // sub folder inside Downloads/VideoSaver
    @Volatile var retry: (() -> Unit)? = null   // starts the same download again (shown as a Retry button when it failed)
    // resume data: after a network error the download continues from here instead of starting over
    @Volatile var hlsDone: Int = 0          // HLS: number of parts already written to the saved file
    @Volatile var hlsTotal: Int = -1        // HLS: part count of the playlist those belong to
    @Volatile var dTotal: Long = -1L        // direct file: total size the finished parts belong to
    @Volatile var doneChunks: BooleanArray? = null   // direct file: which ranged parts are already in the file

    @Synchronized fun addAndFeed(n: Int): Boolean {
        bytes += n
        return feed(bytes)
    }
    private var sMs = 0L
    private var sBytes = 0L
    private var ema = 0.0

    /** Feed the total bytes downloaded so far; returns true when the shown speed changed. */
    @Synchronized fun feed(total: Long): Boolean {
        val now = System.currentTimeMillis()
        if (sMs == 0L) { sMs = now; sBytes = total; return false }
        if (total < sBytes) { sMs = now; sBytes = total; return false }
        val dt = now - sMs
        if (dt < 1000) return false
        val inst = (total - sBytes) * 1000.0 / dt
        ema = if (ema == 0.0) inst else ema * 0.6 + inst * 0.4
        sMs = now
        sBytes = total
        speed = if (ema >= 1048576) String.format("%.1f MB/s", ema / 1048576.0)
        else String.format("%d KB/s", (ema / 1024).toInt())
        return true
    }
}

class MainActivity : AppCompatActivity() {
    companion object {
        /** When the floating button last reached this screen (the button checks that the phone really opened it). */
        @Volatile var autoAt = 0L

        init {
            // Java keeps only 5 idle connections per host by default. With 12-16 parallel parts the rest
            // opened a brand new TLS connection for every part, which is very slow on a weak network.
            System.setProperty("http.keepAlive", "true")
            System.setProperty("http.maxConnections", "40")
        }
    }
    private lateinit var web: WebView
    private lateinit var urlBox: EditText
    private lateinit var foundView: TextView
    private lateinit var status: TextView
    private val found = CopyOnWriteArrayList<Video>()
    private val hiddenUrls = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    @Volatile private var pageUrl = ""
    private val activeKeys = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private lateinit var container: FrameLayout
    private var customView: View? = null
    private var customCb: WebChromeClient.CustomViewCallback? = null
    private val active: AtomicInteger get() = DlCount.n
    private val downloads: CopyOnWriteArrayList<Dl> get() = Store.downloads
    private lateinit var progressBar: ProgressBar
    private val thumbs = java.util.concurrent.ConcurrentHashMap<String, Bitmap>()
    private val thumbLoading = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private val thumbFailed = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private val adHosts = listOf(
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "exoclick.com", "exosrv.com", "juicyads.com", "trafficjunky.com",
        "trafficjunky.net", "popads.net", "popcash.net", "propellerads.com",
        "adsterra.com", "highperformancegate.com", "adnxs.com", "taboola.com",
        "outbrain.com", "mgid.com", "adcash.com", "clickadu.com",
        "hilltopads.net", "tsyndicate.com", "a-ads.com", "ad-maven.com",
        "pubmatic.com", "rubiconproject.com", "criteo.com",
        "amazon-adsystem.com", "adsrvr.org", "onclickads.net", "realsrv.com",
        "adservice.google.com", "pagead2.googlesyndication.com", "imasdk.googleapis.com",
        "moatads.com", "adform.net", "smartadserver.com", "openx.net", "yieldmo.com",
        "ero-advertising.com", "exdynsrv.com", "magsrv.com", "tsyndicate.com"
    )
    private val adPathHints = listOf(
        "/ads/", "/ad/", "/adv/", "/advert", "/vast", "/preroll", "/pre-roll", "/midroll",
        "/banner", "/promo/", "/sponsor", "adserver", "doubleclick", "/vpaid", "ima3"
    )
    private var ua = ""
    private val infos = java.util.concurrent.ConcurrentHashMap<String, VInfo>()
    private val plText = java.util.concurrent.ConcurrentHashMap<String, String>()   // playlists already downloaded
    @Volatile private var pagePoster = ""
    @Volatile private var posterBmp: Bitmap? = null
    @Volatile private var thumbCb: (() -> Unit)? = null   // refreshes whichever dialog is open
    private val injectJs: String by lazy {
        assets.open("yt_inject.js").bufferedReader().use { it.readText() }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onResume() {
        super.onResume()
        if (::web.isInitialized) { try { web.onResume() } catch (e: Exception) { } }
        homeRefresh()
        BubbleService.ensure(applicationContext)
        AppUpdater.check(this)
        if (requireLicense()) {
            License.refreshIfDue(this, 15_000)
            License.watch(this)
        }
    }

    override fun onPause() {
        License.unwatch()
        // nothing keeps playing once the app is left or the screen turns off
        if (::web.isInitialized) {
            try { web.evaluateJavascript("document.querySelectorAll('video,audio').forEach(function(m){try{m.pause()}catch(e){}})", null) } catch (e: Exception) { }
            try { web.onPause() } catch (e: Exception) { }
        }
        super.onPause()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        YtDlp.warmUp(applicationContext)

        web = WebView(this)
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.mediaPlaybackRequiresUserGesture = false
        web.settings.javaScriptCanOpenWindowsAutomatically = false
        web.settings.setSupportZoom(true)
        web.settings.builtInZoomControls = true
        web.settings.displayZoomControls = false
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

            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                progressBar.progress = newProgress
                progressBar.visibility = if (newProgress in 1..99) View.VISIBLE else View.GONE
            }
        }
        web.addJavascriptInterface(object {
            @android.webkit.JavascriptInterface
            fun dl(href: String) {
                runOnUiThread {
                    // only trust calls coming from a YouTube page
                    if (!YouTube.isYoutubePage(web.url)) return@runOnUiThread
                    YouTube.videoUrl(href)?.let { showYouTube(it) }
                }
            }

            @android.webkit.JavascriptInterface
            fun vid(href: String) {
                offer(href, null)
            }

            @android.webkit.JavascriptInterface
            fun media(playing: Boolean) {
                runOnUiThread { setMediaPlaying(playing) }
            }
        }, "VSAndroid")
        // many video sites treat the default WebView browser name differently and refuse to play; look like normal Chrome
        web.settings.userAgentString = web.settings.userAgentString.replace("; wv", "").replace("Version/4.0 ", "")
        web.settings.mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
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
                hiddenUrls.clear()
                pagePoster = ""
                posterBmp = null
                refreshBtn(url)
                urlBox.setText(url)
                view?.evaluateJavascript(sniffJs, null)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                view?.evaluateJavascript(sniffJs, null)
                if (YouTube.isYoutubePage(url)) {
                    view?.evaluateJavascript(injectJs, null)
                } else {
                    grabPoster()
                    view?.postDelayed({ grabPoster() }, 2000)
                }
            }

            override fun doUpdateVisitedHistory(view: WebView?, url: String?, isReload: Boolean) {
                // YouTube changes pages without a real page load, so keep the box/button in sync here
                if (url != null) {
                    // single-page sites switch videos without a page load: forget the old video's links
                    if (!isReload && normKey(url) != normKey(pageUrl)) {
                        found.clear()
                        hiddenUrls.clear()
                        pagePoster = ""
                        posterBmp = null
                    }
                    pageUrl = url
                    urlBox.setText(url)
                    refreshBtn(url)
                }
            }

            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?
            ): WebResourceResponse? {
                val r = request ?: return null
                if (isAdHost(r.url.host ?: "")) {
                    return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                }
                offer(r.url.toString(), r.requestHeaders["Referer"])
                return null
            }
        }

        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        fun styled(b: Button, primary: Boolean = false): Button {
            b.setAllCaps(false)
            b.textSize = 13f
            b.minHeight = px(38)
            b.minimumHeight = px(38)
            b.minWidth = 0
            b.minimumWidth = 0
            b.setPadding(px(12), 0, px(12), 0)
            if (primary) {
                b.backgroundTintList = ColorStateList.valueOf(Color.parseColor("#2FB350"))
                b.setTextColor(Color.WHITE)
            }
            return b
        }

        fun iconBtn(res: Int, desc: String, onClick: () -> Unit) = ImageView(this).apply {
            setImageResource(res)
            setColorFilter(Color.parseColor("#FFFFFF"))
            contentDescription = desc
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(Color.parseColor("#2C2C2E"), 14f)
            setOnClickListener { onClick() }
        }
        val iconLp = { LinearLayout.LayoutParams(px(38), px(38)).apply { setMargins(px(3), 0, px(3), 0) } }
        val back = iconBtn(R.drawable.ic_back, "Back") { if (web.canGoBack()) web.goBack() }
        val reload = iconBtn(R.drawable.ic_reload, "Reload") { web.reload() }
        urlBox = EditText(this).apply {
            hint = "Enter a link"
            isSingleLine = true
            textSize = 14f
            inputType = InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setTextColor(Color.parseColor("#FFFFFF"))
            setHintTextColor(Color.parseColor("#636366"))
            background = rounded(Color.parseColor("#000000"), 14f, Color.parseColor("#38383A"), 1f)
            setPadding(px(14), 0, px(14), 0)
            setOnEditorActionListener { _, _, _ -> go(); true }
        }
        val goBtn = iconBtn(R.drawable.ic_go, "Go") { go() }
        goBtn.setColorFilter(Color.WHITE)
        goBtn.background = rounded(Color.parseColor("#34C759"), 18f)
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#111113"))
            setPadding(px(6), px(8), px(6), px(8))
            addView(back, iconLp())
            addView(reload, iconLp())
            addView(urlBox, LinearLayout.LayoutParams(0, px(38), 1f).apply { setMargins(px(3), 0, px(3), 0) })
            addView(goBtn, iconLp())
        }
        progressBar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            visibility = View.GONE
            progressTintList = ColorStateList.valueOf(Color.parseColor("#34C759"))
        }
        fun bigBtn(t: String, onClick: () -> Unit) = TextView(this).apply {
            text = t
            textSize = 13f
            maxLines = 1
            gravity = Gravity.CENTER
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = buttonBg(10f)
            setOnClickListener { onClick() }
        }
        val dlView = bigBtn("Found video (0)") { showList() }
        foundView = dlView
        val listBtn = bigBtn("Downloads") {
            startActivity(Intent(this@MainActivity, DownloadsActivity::class.java))
        }
        status = TextView(this).apply {
            gravity = Gravity.CENTER
            textSize = 11f
            setTextColor(Color.parseColor("#8E8E93"))
            setPadding(0, px(4), 0, 0)
            visibility = View.GONE
        }
        val pasteBtn = bigBtn("Paste link") { openPaste() }
        val settingsBtn = iconBtn(R.drawable.ic_settings, "Settings") { showSettingsDialog() }.apply {
            setColorFilter(Color.WHITE)
            background = buttonBg(10f)
        }
        val bottomRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(px(8), px(8), px(8), px(10))
            addView(settingsBtn, LinearLayout.LayoutParams(px(38), px(40)).apply { rightMargin = px(6) })
            addView(dlView, LinearLayout.LayoutParams(0, px(40), 1.5f).apply { rightMargin = px(6) })
            addView(pasteBtn, LinearLayout.LayoutParams(0, px(40), 1f).apply { rightMargin = px(6) })
            addView(listBtn, LinearLayout.LayoutParams(0, px(40), 1.1f))
        }
        val bottomPanel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#111113"))
            addView(status, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(bottomRow, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(progressBar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, px(3)))
            addView(web, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(bottomPanel, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        container = FrameLayout(this).apply {
            addView(root, FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        container.addView(buildHome(), FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        window.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        setContentView(container)
        window.statusBarColor = Color.parseColor("#F4F1EA")
        window.navigationBarColor = Color.parseColor("#F4F1EA")
        WindowInsetsControllerCompat(window, container).apply {
            isAppearanceLightStatusBars = true
            isAppearanceLightNavigationBars = true
        }
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }

        web.loadUrl("about:blank")

        // links shared from other apps open the paste page
        addOnNewIntentListener { handleShare(it); handleBrowse(it); handleBatch(it) }
        container.post { handleShare(intent); handleBrowse(intent); handleBatch(intent); Pending.resumeAll(applicationContext) }
    }

    // ---------------------------------------------------------------------------------------------
    //  Home screen: no browser, no "Found video". Search box + small tiles for every feature.
    //  Tap a tile with a flow (Paste link, Bots, Floating button) and it opens right under its row.
    //  (The page engine is still there underneath, because the paste page uses it to read links.)
    // ---------------------------------------------------------------------------------------------
    private var homeRefresh: () -> Unit = {}

    private fun buildHome(): View {
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        val cBg = Color.parseColor("#F4F1EA")
        val cBar = Color.parseColor("#F4F1EA")
        val cCard = Color.parseColor("#FFFFFF")
        val cField = Color.parseColor("#F4F1EA")
        val cAccent = Color.parseColor("#0F9D6E")
        val cText = Color.parseColor("#16231E")
        val cSub = Color.parseColor("#6B756F")
        val cChip = Color.parseColor("#F4F1EA")
        val cLine = Color.parseColor("#E4E0D6")
        val act = this
        lateinit var scroll: ScrollView
        lateinit var renderTiles: (Boolean) -> Unit
        var openTile: String? = null
        var query = ""

        fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
            text = t; textSize = size; setTextColor(color)
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        fun btn(label: String, filled: Boolean, onClick: () -> Unit) = TextView(this).apply {
            text = label
            textSize = 13f
            gravity = Gravity.CENTER
            minimumHeight = px(40)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setTextColor(if (filled) Color.WHITE else cText)
            background = rounded(if (filled) cAccent else cField, 12f)
            setOnClickListener { onClick() }
        }
        fun detach(v: View) { (v.parent as? android.view.ViewGroup)?.removeView(v) }
        fun stack(vararg v: View) = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            v.forEachIndexed { i, x -> addView(x, LinearLayout.LayoutParams(-1, -2).apply { if (i > 0) topMargin = px(10) }) }
        }

        // header: logo, name + key time, settings
        val keyTv = tv("", 11f, cSub)
        fun refreshKey() {
            val t = License.timeLeftLive(act)
            keyTv.text = "Key: $t"
            keyTv.setTextColor(when (t) {
                "Expired", "No active key" -> Color.parseColor("#C0392B")
                "Lifetime" -> cAccent
                else -> cSub
            })
        }
        refreshKey()
        val settingsBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_settings)
            setColorFilter(cText)
            contentDescription = "Settings"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(cCard, 14f)
            setOnClickListener { showSettingsDialog() }
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(cBar)
            setPadding(px(14), px(10), px(14), px(10))
            addView(ImageView(act).apply {
                setImageResource(R.mipmap.ic_launcher)
                scaleType = ImageView.ScaleType.CENTER_CROP
                outlineProvider = object : android.view.ViewOutlineProvider() {
                    override fun getOutline(v: View, o: android.graphics.Outline) { o.setOval(0, 0, v.width, v.height) }
                }
                clipToOutline = true
            }, LinearLayout.LayoutParams(px(38), px(38)))
            addView(LinearLayout(act).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, 0, 0)
                addView(tv("Vidro", 17f, cText, true))
                addView(keyTv)
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(settingsBtn, LinearLayout.LayoutParams(px(38), px(38)))
        }

        // ---- flows that open inside a tile ----
        // Paste link
        val linkBox = EditText(this).apply {
            hint = "Paste one link, or many links at once"
            textSize = 14f
            setTextColor(cText)
            setHintTextColor(cSub)
            setSingleLine(true)
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_URI
            background = rounded(cField, 12f)
            setPadding(px(12), px(10), px(12), px(10))
        }
        val msg = tv("Paste a video link, then tap Download.", 12f, cSub)
        val pasteContent = stack(
            linkBox,
            LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                addView(btn("Paste", false) {
                    try {
                        val cm = getSystemService(android.content.Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                        val t = cm.primaryClip?.getItemAt(0)?.coerceToText(act)?.toString() ?: ""
                        if (t.isNotBlank()) { linkBox.setText(t.trim()); msg.text = "Paste a video link, then tap Download."; msg.setTextColor(cSub) } else toast("Nothing copied yet")
                    } catch (e: Exception) { }
                }, LinearLayout.LayoutParams(0, px(40), 1f).apply { rightMargin = px(8) })
                addView(btn("Download", true) {
                    val t = linkBox.text.toString().trim()
                    if (!t.contains("http", true)) {
                        msg.text = "That is not a link. A video link starts with http"
                        msg.setTextColor(Color.parseColor("#C0392B"))
                    } else {
                        linkBox.setText("")
                        openPaste(t)
                    }
                }, LinearLayout.LayoutParams(0, px(40), 1f))
            },
            msg
        )
        // Bots
        fun botItem(title: String, sub: String, subColor: Int, iconBg: Int, open: () -> Unit) = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(cField, 12f)
            setPadding(px(10), px(10), px(10), px(10))
            isClickable = true
            isFocusable = true
            addView(FrameLayout(act).apply {
                background = android.graphics.drawable.GradientDrawable().apply { shape = android.graphics.drawable.GradientDrawable.OVAL; setColor(iconBg) }
                addView(ImageView(act).apply { setImageResource(R.drawable.ic_wa_bot); setColorFilter(Color.WHITE) },
                    FrameLayout.LayoutParams(px(15), px(15), Gravity.CENTER))
            }, LinearLayout.LayoutParams(px(28), px(28)))
            addView(LinearLayout(act).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(10), 0, 0, 0)
                addView(tv(title, 14f, cText, true))
                addView(tv(sub, 11f, subColor).apply { setPadding(0, px(1), 0, 0) })
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(tv("›", 20f, cSub))
            setOnClickListener { open() }
        }
        val botsContent = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        fun fillBots() {
            botsContent.removeAllViews()
            Bot.checkStillLinked(applicationContext)
            botsContent.addView(botItem("WhatsApp Bot",
                if (Bot.confirmed(act)) "Linked • +" + Bot.number(act) else "Not linked",
                if (Bot.confirmed(act)) cAccent else cSub, Color.parseColor("#25D366")) { startActivity(Intent(act, BotActivity::class.java)) },
                LinearLayout.LayoutParams(-1, -2))
            botsContent.addView(botItem("Telegram Bot",
                if (Bot.tgLinked(act)) "Connected • @" + Bot.tgUsername(act) else "Not connected",
                if (Bot.tgLinked(act)) Color.parseColor("#2AABEE") else cSub, Color.parseColor("#2AABEE")) { startActivity(Intent(act, TelegramBotActivity::class.java)) },
                LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(10) })
        }
        fillBots()
        // Floating button
        val bubbleKnob = View(this).apply { background = android.graphics.drawable.GradientDrawable().apply { shape = android.graphics.drawable.GradientDrawable.OVAL; setColor(Color.WHITE) } }
        val bubblePill = FrameLayout(this).apply { addView(bubbleKnob, FrameLayout.LayoutParams(px(22), px(22)).apply { topMargin = px(2) }) }
        fun paintPill(animate: Boolean) {
            val on = BubbleService.isOn(act)
            bubblePill.background = rounded(if (on) cAccent else cLine, 13f)
            val x = if (on) px(24).toFloat() else px(2).toFloat()
            if (animate) bubbleKnob.animate().translationX(x).setDuration(120).start() else bubbleKnob.translationX = x
        }
        paintPill(false)
        bubblePill.setOnClickListener { BubbleService.toggle(act); paintPill(true); homeRefresh() }
        val bubbleContent = stack(
            tv("A small button that floats over other apps. Copy a link, tap it, and the video is downloaded for you.", 12f, cSub),
            LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(tv("Show the button", 13f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
                addView(bubblePill, LinearLayout.LayoutParams(px(48), px(26)))
            }
        )

        // ---- tiles ----
        class Tile(val title: String, val icon: Int, val words: String, val badge: () -> Pair<String, Int>,
                   val content: View?, val open: (() -> Unit)?)
        val tiles = listOf(
            Tile("Paste link", R.drawable.ic_copy, "download url video link", { "Download" to cSub }, pasteContent, null),
            Tile("Downloads", R.drawable.ic_play, "files videos saved", { "Videos and files" to cSub }, null) { startActivity(Intent(act, DownloadsActivity::class.java)) },
            Tile("Bots", R.drawable.ic_wa_bot, "whatsapp telegram bot", {
                val n = (if (Bot.confirmed(act)) 1 else 0) + (if (Bot.tgLinked(act)) 1 else 0)
                (if (n == 0) "None linked" else "$n linked") to (if (n > 0) cAccent else cSub)
            }, botsContent, null),
            Tile("Floating button", R.drawable.ic_go, "bubble overlay", {
                if (BubbleService.isOn(act)) "On" to cAccent else "Off" to cSub
            }, bubbleContent, null),
            Tile("Music", R.drawable.ic_headphones, "songs player audio search", { "Coming soon" to cSub }, null) { toast("Music is coming soon") },
            Tile("Private vault", R.drawable.ic_lock, "locked hidden secret", { "Locked videos" to cSub }, null) { startActivity(Intent(act, VaultActivity::class.java)) },
            Tile("Status saver", R.drawable.ic_share, "whatsapp status save", { "WhatsApp" to cSub }, null) { startActivity(Intent(act, StatusActivity::class.java)) },
            Tile("Invite friends", R.drawable.ic_invite, "free key share", { "+1 day free" to cSub }, null) { startActivity(Intent(act, InviteActivity::class.java)) }
        )
        val tileViews = HashMap<String, LinearLayout>()
        val badgeViews = HashMap<String, TextView>()
        fun tileView(t: Tile): LinearLayout = tileViews.getOrPut(t.title) {
            LinearLayout(act).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                isClickable = true
                isFocusable = true
                setPadding(px(6), px(10), px(6), px(10))
                minimumHeight = px(80)
                if (t.title == "Music") alpha = 0.4f   // greyed out while Music is off
                addView(FrameLayout(act).apply {
                    background = android.graphics.drawable.GradientDrawable().apply { shape = android.graphics.drawable.GradientDrawable.OVAL; setColor(cChip) }
                    addView(ImageView(act).apply { setImageResource(t.icon); setColorFilter(cAccent) },
                        FrameLayout.LayoutParams(px(18), px(18), Gravity.CENTER))
                }, LinearLayout.LayoutParams(px(36), px(36)))
                addView(tv(t.title, 12.5f, cText, true).apply { gravity = Gravity.CENTER; maxLines = 1; setPadding(0, px(6), 0, 0) })
                val b = tv("", 10.5f, cSub).apply { gravity = Gravity.CENTER; maxLines = 1; setPadding(0, px(1), 0, 0) }
                badgeViews[t.title] = b
                addView(b)
                setOnClickListener {
                    if (t.content == null) t.open?.invoke()
                    else { openTile = if (openTile == t.title) null else t.title; renderTiles(openTile != null) }
                }
            }
        }
        fun detailView(t: Tile) = LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(cCard, 16f)
            setPadding(px(14), px(12), px(14), px(14))
            addView(LinearLayout(act).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(tv(t.title, 15f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
                addView(tv("✕", 14f, cSub).apply {
                    setPadding(px(10), px(4), px(2), px(4))
                    setOnClickListener { openTile = null; renderTiles(false) }
                })
            })
            addView(View(act).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { topMargin = px(10); bottomMargin = px(12) })
            detach(t.content!!)
            addView(t.content, LinearLayout.LayoutParams(-1, -2))
        }
        val gridBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val emptyNote = tv("Nothing found", 12f, cSub).apply { gravity = Gravity.CENTER; visibility = View.GONE; setPadding(0, px(10), 0, px(10)) }
        fun render(scrollTo: Boolean) {
            gridBox.removeAllViews()
            val q = query.trim().lowercase()
            val vis = tiles.filter { q.isEmpty() || (it.title + " " + it.words).lowercase().contains(q) }
            var i = 0
            while (i < vis.size) {
                val pair = vis.subList(i, minOf(i + 2, vis.size))
                val row = LinearLayout(act).apply { orientation = LinearLayout.HORIZONTAL }
                pair.forEachIndexed { k, t ->
                    val v = tileView(t)
                    detach(v)
                    v.background = rounded(cCard, 16f).apply { if (openTile == t.title) setStroke(px(2), cAccent) }
                    row.addView(v, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { if (k == 0) rightMargin = px(5) else leftMargin = px(5) })
                }
                if (pair.size == 1) row.addView(View(act), LinearLayout.LayoutParams(0, 0, 1f).apply { leftMargin = px(5) })
                gridBox.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(8) })
                val open = pair.firstOrNull { it.title == openTile }
                if (open != null) {
                    val dv = detailView(open)
                    gridBox.addView(dv, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
                    if (scrollTo) dv.postDelayed({ scroll.smoothScrollTo(0, (gridBox.top + dv.top - px(10)).coerceAtLeast(0)) }, 120)
                }
                i += 2
            }
            emptyNote.visibility = if (vis.isEmpty()) View.VISIBLE else View.GONE
            for (t in tiles) { val (txt, col) = t.badge(); badgeViews[t.title]?.let { it.text = txt; it.setTextColor(col) } }
        }
        renderTiles = { sc -> render(sc) }
        homeRefresh = { refreshKey(); fillBots(); paintPill(false); for (t in tiles) { val (txt, col) = t.badge(); badgeViews[t.title]?.let { it.text = txt; it.setTextColor(col) } } }

        val search = EditText(this).apply {
            hint = "Search"
            textSize = 14f
            setTextColor(cText)
            setHintTextColor(cSub)
            setSingleLine(true)
            background = rounded(cCard, 14f)
            setPadding(px(16), px(10), px(16), px(10))
            addTextChangedListener(object : android.text.TextWatcher {
                override fun afterTextChanged(s: android.text.Editable?) { query = s?.toString() ?: ""; renderTiles(false) }
                override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
                override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
            })
        }
        openTile = "Paste link"      // the most used one starts open
        render(false)

        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(14), px(12), px(14), px(14))
            addView(search, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
            addView(tv("My tools", 14f, cText, true).apply { setPadding(px(4), 0, 0, px(8)) })
            addView(gridBox, LinearLayout.LayoutParams(-1, -2))
            addView(emptyNote, LinearLayout.LayoutParams(-1, -2))
        }
        scroll = ScrollView(this).apply { isFillViewport = true; addView(content, FrameLayout.LayoutParams(-1, -2)) }
        val home = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            isClickable = true      // the page engine underneath must not get any touch
            addView(header, LinearLayout.LayoutParams(-1, -2))
            addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        }
        val tick = object : Runnable {
            override fun run() { refreshKey(); if (home.isAttachedToWindow) home.postDelayed(this, 1000) }
        }
        home.post(tick)
        return home
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (customView != null) hideCustom()
        else {
            // Back on the first page leaves the app: stop any video / sound of the page and close the screen, so nothing
            // goes on in the background (Android 12+ would otherwise only hide the app and let the video play on)
            try { web.evaluateJavascript("document.querySelectorAll('video,audio').forEach(function(m){try{m.pause()}catch(e){}})", null) } catch (e: Exception) { }
            try { web.onPause() } catch (e: Exception) { }
            web.removeCallbacks(mediaStop)
            mediaOn = false
            try { stopService(Intent(this, PlaybackService::class.java)) } catch (e: Exception) { }
            finish()
        }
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

    /** A link the page loaded or the page script reported: add it to the found list when it looks like a real video. */
    private fun offer(raw: String, referer: String?) {
        val u = stripRange(raw)
        val p = u.substringBefore("?").lowercase()
        if (p.endsWith(".mp4") || p.endsWith(".m3u8") || p.endsWith(".webm") ||
            u.contains("mime_type=video") || u.contains("/video/tos/")) {
            val k = normKey(u)
            if (!isAdUrl(u) && !isJunkSegment(u) && !isAudioOnlyStream(u) && found.none { normKey(it.url) == k }) {
                val ref = referer ?: pageUrl
                val vid = Video(u, ref)
                found.add(vid)
                runOnUiThread { refreshBtn(web.url); grabPoster() }
                thread {
                    try {
                        if (p.endsWith(".m3u8")) {
                            val t = fetchText(u, ref)
                            plText[u] = t
                            hideMaps(t, u)
                            if (t.contains("#EXT-X-STREAM-INF")) hideChildren(t, u)
                        } else {
                            probe(vid, infos.getOrPut(u) { VInfo() })
                        }
                    } catch (e: Exception) {
                    }
                    runOnUiThread { refreshBtn(web.url) }
                }
            }
        }
    }

    /** Page script that reports video links the plain request watcher misses (players that fetch from script, links inside the page data). */
    private val sniffJs = """
(function(){
 if(window.__vsSniff)return; window.__vsSniff=1;
 var seen={};
 function rep(u){ try{ if(!u||typeof u!=='string')return; u=u.replace(/\\\//g,'/'); if(u.indexOf('//')===0)u=location.protocol+u; if(!/^https?:/.test(u))return; if(seen[u])return; seen[u]=1; VSAndroid.vid(u);}catch(e){} }
 function chk(u){ if(u&&/\.(mp4|m3u8|webm)(\?|${'$'})/i.test(String(u).split('#')[0]))rep(String(u)); }
 try{ var xo=XMLHttpRequest.prototype.open; XMLHttpRequest.prototype.open=function(m,u){ try{chk(u)}catch(e){} return xo.apply(this,arguments); }; }catch(e){}
 try{ var f=window.fetch; if(f)window.fetch=function(a){ try{ chk(typeof a==='string'?a:(a&&a.url)); }catch(e){} return f.apply(this,arguments); }; }catch(e){}
 function scan(){
  try{
   var v=document.querySelectorAll('video');
   for(var i=0;i<v.length;i++){ chk(v[i].currentSrc); chk(v[i].src); var s=v[i].querySelectorAll('source'); for(var j=0;j<s.length;j++)chk(s[j].src); }
   var h=document.documentElement.innerHTML.replace(/\\\//g,'/');
   var m=h.match(/https?:\/\/[^\s"'<>\\)]+?\.(?:mp4|m3u8)(?:\?[^\s"'<>\\)]*)?/g);
   if(m){ for(var k=0;k<m.length&&k<40;k++)rep(m[k]); }
  }catch(e){}
 }
 setInterval(scan,2000); scan();
})();
"""

    private fun isAdHost(host: String): Boolean =
        adHosts.any { host == it || host.endsWith(".$it") }

    /** True when the video link itself looks like an ad (host or path). */
    private fun isAdUrl(u: String): Boolean {
        val host = Uri.parse(u).host ?: ""
        if (isAdHost(host) || host.startsWith("ads.") || host.startsWith("ad.") || host.startsWith("adserver")) return true
        val low = u.substringBefore("?").lowercase()
        return adPathHints.any { low.contains(it) }
    }

    private fun progress(dl: Dl, t: String) {
        dl.base = t
        val full = if (dl.speed.isNotEmpty()) "$t • ${dl.speed}" else t
        dl.text = full
        refreshStatus()
        getSystemService(NotificationManager::class.java)
            .notify(KeepAliveService.ID, KeepAliveService.build(applicationContext, full, true))
    }

    /** Finished-download notification: tapping it opens the saved video (or the Downloads screen on failure). */
    private fun notifyDone(t: String, dl: Dl? = null) {
        val id = (System.currentTimeMillis() % 100000).toInt() + 10
        var pi: PendingIntent? = null
        if (dl != null && dl.uri.isNotEmpty()) {
            val u = Uri.parse(dl.uri)
            val i = Intent(Intent.ACTION_VIEW)
                .setDataAndType(u, dl.mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            i.clipData = ClipData.newRawUri("video", u)
            pi = PendingIntent.getActivity(this, id, i,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        getSystemService(NotificationManager::class.java)
            .notify(id, KeepAliveService.build(applicationContext, t, false, pi))
    }

    private fun go() {
        val t = urlBox.text.toString().trim()
        if (t.isEmpty()) return
        val target = if (t.startsWith("http://") || t.startsWith("https://")) t
            else if (t.contains(".") && !t.contains(" ")) "https://$t"
            else { toast("Enter a link, like example.com"); return }
        web.loadUrl(target)
    }

    private var curToast: Toast? = null
    private var lastToastMsg = ""
    private var lastToastAt = 0L

    /** One message at a time: the same message is not shown again while it is still on the screen. */
    private fun toast(m: String) {
        val now = System.currentTimeMillis()
        if (m == lastToastMsg && now - lastToastAt < 3500) return
        lastToastMsg = m
        lastToastAt = now
        curToast?.cancel()
        curToast = Toast.makeText(this, m, Toast.LENGTH_LONG).also { it.show() }
    }
    private fun ui(f: () -> Unit) = runOnUiThread { f() }
    private fun isHls(v: Video) = v.url.substringBefore("?").lowercase().endsWith(".m3u8")

    private fun headFile(url: String, ref: String, f: File, max: Int): Long {
        val c = open(url, ref)
        c.setRequestProperty("Range", "bytes=0-${max - 1}")
        val code = c.responseCode
        if (code !in 200..299) throw Exception("HTTP $code")
        var total = -1L
        if (code == 206) {
            total = c.getHeaderField("Content-Range")?.substringAfterLast("/")?.toLongOrNull() ?: -1L
        }
        c.inputStream.use { inp ->
            f.outputStream().use { o ->
                val buf = ByteArray(32 * 1024)
                var got = 0
                while (got < max) {
                    val n = inp.read(buf, 0, minOf(buf.size, max - got))
                    if (n < 0) break
                    o.write(buf, 0, n)
                    got += n
                }
            }
        }
        c.disconnect()
        return total
    }

    private fun tailInto(url: String, ref: String, f: File, total: Long, tail: Long) {
        val start = total - tail
        val c = open(url, ref)
        c.setRequestProperty("Range", "bytes=$start-${total - 1}")
        if (c.responseCode != 206) {
            c.disconnect()
            return
        }
        RandomAccessFile(f, "rw").use { raf ->
            raf.setLength(total)
            raf.seek(start)
            c.inputStream.use { inp ->
                val buf = ByteArray(32 * 1024)
                var n = inp.read(buf)
                while (n >= 0) {
                    raf.write(buf, 0, n)
                    n = inp.read(buf)
                }
            }
        }
        c.disconnect()
    }

    private fun scaleThumb(fr: Bitmap?): Bitmap? = fr?.let {
        val w = 160
        val ht = (it.height * w / it.width.coerceAtLeast(1)).coerceAtLeast(1)
        Bitmap.createScaledBitmap(it, w, ht, true)
    }

    private fun readDur(r: MediaMetadataRetriever, info: VInfo) {
        if (info.dur > 0) return
        val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: return
        if (ms > 0) info.dur = ms / 1000.0
    }

    private fun frameFrom(f: File, info: VInfo): Bitmap? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(f.absolutePath)
            readDur(r, info)
            scaleThumb(
                r.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: r.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            )
        } catch (e: Exception) {
            null
        } finally {
            try { r.release() } catch (e: Exception) { }
        }
    }

    /** Lets Android stream the video itself (works when the moov atom is at the end, HLS, etc.). */
    private fun frameFromUrl(url: String, ref: String, info: VInfo): Bitmap? {
        val r = MediaMetadataRetriever()
        return try {
            val h = HashMap<String, String>()
            h["User-Agent"] = ua
            if (ref.isNotEmpty()) h["Referer"] = ref
            CookieManager.getInstance().getCookie(url)?.let { h["Cookie"] = it }
            r.setDataSource(url, h)
            readDur(r, info)
            scaleThumb(
                r.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: r.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            )
        } catch (e: Throwable) {
            null
        } finally {
            try { r.release() } catch (e: Exception) { }
        }
    }

    private fun hlsFirstSegment(v: Video): String? {
        var pl = v.url
        var text = fetchText(pl, v.referer)
        if (text.contains("#EXT-X-STREAM-INF")) {
            val next = text.lines().dropWhile { !it.startsWith("#EXT-X-STREAM-INF") }
                .drop(1).firstOrNull { it.isNotBlank() && !it.startsWith("#") } ?: return null
            pl = resolve(pl, next.trim())
            text = fetchText(pl, v.referer)
        }
        if (text.lines().any { it.startsWith("#EXT-X-KEY") && !it.contains("METHOD=NONE") }) return null
        if (text.contains("#EXT-X-MAP")) return null
        val seg = text.lines().map { it.trim() }
            .firstOrNull { it.isNotEmpty() && !it.startsWith("#") } ?: return null
        return resolve(pl, seg)
    }

    private fun thumbFromFile(v: Video, info: VInfo): Bitmap? {
        val f = File(cacheDir, "thumb_${System.nanoTime()}")
        return try {
            if (isHls(v)) {
                val seg = hlsFirstSegment(v) ?: return null
                headFile(seg, v.referer, f, 2 * 1024 * 1024)
                frameFrom(f, info)
            } else {
                val max = 3 * 1024 * 1024
                val total = headFile(v.url, v.referer, f, max)
                var bmp = frameFrom(f, info)
                if (bmp == null && total > max) {
                    tailInto(v.url, v.referer, f, total, 3L * 1024 * 1024)
                    bmp = frameFrom(f, info)
                }
                bmp
            }
        } catch (e: Exception) {
            null
        } finally {
            f.delete()
        }
    }

    /** 1) first bytes of the file  2) let Android stream it  3) the page's own poster / og:image */
    private fun makeThumb(v: Video, info: VInfo): Bitmap? {
        thumbFromFile(v, info)?.let { return it }
        frameFromUrl(v.url, v.referer, info)?.let { return it }
        val p = pagePoster
        if (p.startsWith("http")) {
            YouTube.fetchBitmap(p)?.let { return scaleThumb(it) }
        }
        return null
    }

    /** Finds out the size / length of a candidate so the real video can be told apart from ads. */
    private fun probe(v: Video, info: VInfo) {
        try {
            if (isHls(v)) {
                var pl = v.url
                var text = plText[pl] ?: fetchText(pl, v.referer).also { plText[pl] = it }
                var bw = 0L
                if (text.contains("#EXT-X-STREAM-INF")) {
                    val best = parseVariants(text, pl).firstOrNull() ?: return
                    bw = best.bw
                    pl = best.url
                    text = fetchText(pl, v.referer)
                }
                var d = 0.0
                for (l in text.lines()) {
                    if (l.startsWith("#EXTINF:")) {
                        d += l.removePrefix("#EXTINF:").substringBefore(",").trim().toDoubleOrNull() ?: 0.0
                    }
                }
                if (d > 0) {
                    info.dur = d
                    if (bw > 0) info.size = (bw / 8.0 * d).toLong()
                }
            } else {
                val c = open(v.url, v.referer)
                c.setRequestProperty("Range", "bytes=0-0")
                val code = c.responseCode
                val total = if (code == 206)
                    c.getHeaderField("Content-Range")?.substringAfterLast("/")?.toLongOrNull() ?: -1L
                else c.contentLengthLong
                c.disconnect()
                if (total > 0) info.size = total
            }
        } catch (e: Exception) {
        }
    }

    /** Reads the page's poster / og:image and downloads it, so something shows instantly in the dialogs. */
    private fun grabPoster() {
        if (YouTube.isYoutubePage(web.url) || posterBmp != null) return
        val js = """(function(){var v=document.querySelector('video[poster]');var p=v?v.poster:'';
            if(!p){var m=document.querySelector('meta[property="og:image"],meta[name="twitter:image"]');p=m?m.content:''}
            if(!p){var l=document.querySelector('link[rel="image_src"]');p=l?l.href:''}
            if(p){try{p=new URL(p,location.href).href}catch(e){}}
            return p||''})()"""
        web.evaluateJavascript(js) { res ->
            val p = try { org.json.JSONTokener(res ?: "").nextValue() as? String } catch (e: Exception) { null }
            if (!p.isNullOrEmpty() && p != pagePoster) {
                pagePoster = p
                if (p.startsWith("http")) thread {
                    val bmp = YouTube.fetchBitmap(p)
                    if (bmp != null && pagePoster == p) {
                        val w = 480
                        val ht = (bmp.height * w / bmp.width.coerceAtLeast(1)).coerceAtLeast(1)
                        posterBmp = try { Bitmap.createScaledBitmap(bmp, w, ht, true) } catch (e: Throwable) { bmp }
                        ui { thumbCb?.invoke() }
                    }
                }
            }
        }
    }

    private fun hideChildren(master: String, base: String) {
        val lines = master.lines()
        for (i in lines.indices) {
            val l = lines[i].trim()
            if (l.startsWith("#EXT-X-STREAM-INF")) {
                val next = lines.drop(i + 1).firstOrNull { it.isNotBlank() && !it.startsWith("#") } ?: continue
                try { hiddenUrls.add(resolve(base, next.trim()).substringBefore("?")) } catch (e: Exception) { }
            } else if (l.startsWith("#EXT-X-MEDIA")) {
                val uri = Regex("URI=\"([^\"]+)\"").find(l)?.groupValues?.get(1) ?: continue
                try { hiddenUrls.add(resolve(base, uri).substringBefore("?")) } catch (e: Exception) { }
            }
        }
    }

    /** Same video even when the query string (tokens, timestamps) changes. */
    private fun normKey(u: String): String {
        val x = Uri.parse(u)
        return (x.host ?: "") + (x.path ?: "")
    }

    /** init segments, chunks and fragments are parts of a stream, not videos. */
    private val junkName = Regex("(?i)(^|[-_.])(init|initialization|seg|segment|chunk|frag|fragment)([-_.]?\\d*)([-_.]|$)")
    /** hover previews / teasers / sprites that sites load for thumbnails, not the real video */
    private val previewHint = Regex("(?i)(video_with_sound|videowithsound|preview|teaser|trailer|thumb|sprite|hover|/previews?/|_mini|_short)")
    /** Facebook / Instagram video links often end in bytestart=..&byteend=.. which would download only a piece. Remove them. */
    private fun stripRange(u: String): String {
        if (!u.contains("bytestart=") && !u.contains("byteend=")) return u
        return u.replace(Regex("(bytestart|byteend)=\\d+&?"), "").trimEnd('&', '?')
    }

    /** Facebook / Instagram split sound and picture; a stream tagged "audio" is only the sound, not a video. */
    private fun isAudioOnlyStream(u: String): Boolean {
        val efg = try { Uri.parse(u).getQueryParameter("efg") } catch (e: Exception) { null } ?: return false
        return try {
            val j = String(android.util.Base64.decode(efg, android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP or android.util.Base64.NO_PADDING))
            Regex("\"vencode_tag\"\\s*:\\s*\"([^\"]*)\"").find(j)?.groupValues?.get(1)?.contains("audio", ignoreCase = true) == true
        } catch (e: Exception) {
            false
        }
    }

    private fun isJunkSegment(u: String): Boolean {
        val name = Uri.parse(u).lastPathSegment ?: return false
        if (name.endsWith(".m4s", true)) return true
        if (previewHint.containsMatchIn(u.substringBefore("?").substringAfter("://"))) return true
        return junkName.containsMatchIn(name.substringBeforeLast("."))
    }

    /** Hides the init segments (EXT-X-MAP) a playlist points to. */
    private fun hideMaps(playlist: String, base: String) {
        for (l in playlist.lines()) {
            if (!l.startsWith("#EXT-X-MAP")) continue
            val uri = Regex("URI=\"([^\"]+)\"").find(l)?.groupValues?.get(1) ?: continue
            try { hiddenUrls.add(resolve(base, uri).substringBefore("?")) } catch (e: Exception) { }
        }
    }

    /** A direct file that was measured and is only a few KB is a helper file, not a video. */
    private fun isTiny(v: Video): Boolean {
        if (isHls(v)) return false
        val i = infos[v.url] ?: return false
        return i.size in 0..300_000L && i.dur <= 0
    }

    /** Detected videos without quality playlists / audio playlists of a master playlist. */
    private fun visible(): List<Video> =
        found.filter { !hiddenUrls.contains(it.url.substringBefore("?")) && !isTiny(it) }

    private fun refreshBtn(url: String?) {
        val t = if (YouTube.videoUrl(url) != null) "Found video (YouTube)"
        else "Found video (${visible().size})"
        foundView.text = t
    }

    // ---- background playback: music / video keeps playing when the app is minimised or the screen is off ----
    private val bgJs = """(function(){
        try{
          Object.defineProperty(document,'hidden',{get:function(){return false},configurable:true});
          Object.defineProperty(document,'webkitHidden',{get:function(){return false},configurable:true});
          Object.defineProperty(document,'visibilityState',{get:function(){return 'visible'},configurable:true});
          Object.defineProperty(document,'webkitVisibilityState',{get:function(){return 'visible'},configurable:true});
        }catch(e){}
        if(window.__vsBg)return; window.__vsBg=true;
        var stop=function(e){e.stopImmediatePropagation()};
        document.addEventListener('visibilitychange',stop,true);
        document.addEventListener('webkitvisibilitychange',stop,true);
        window.addEventListener('pagehide',stop,true);
        function st(){try{var m=document.querySelectorAll('video,audio'),p=false;
          for(var i=0;i<m.length;i++){if(!m[i].paused&&!m[i].ended&&m[i].readyState>2){p=true;break}}
          VSAndroid.media(p)}catch(e){}}
        ['play','playing','pause','ended','emptied','waiting'].forEach(function(ev){
          document.addEventListener(ev,function(){setTimeout(st,60)},true)});
        setInterval(st,4000);
      })();"""
    private var mediaOn = false
    private val mediaStop = Runnable {
        if (mediaOn) {
            mediaOn = false
            try { stopService(Intent(this, PlaybackService::class.java)) } catch (e: Exception) { }
        }
    }

    private val BG_PLAY = false   // background playback is switched off
    private fun setMediaPlaying(playing: Boolean) {
        // background playback is switched off: no foreground playback service, the page stops when the app is left
        if (!BG_PLAY) return
        if (playing) {
            web.removeCallbacks(mediaStop)
            if (!mediaOn) {
                try {
                    startForegroundService(Intent(this, PlaybackService::class.java))
                    mediaOn = true
                } catch (e: Exception) {
                }
            }
        } else if (mediaOn) {
            // wait a little: songs change, and the player may pause for a moment
            web.removeCallbacks(mediaStop)
            web.postDelayed(mediaStop, 5000)
        }
    }

    override fun onDestroy() {
        if (::web.isInitialized) {
            web.removeCallbacks(mediaStop)
            // free the WebView (it leaked before: page, cookies handlers and JS bridge stayed in memory)
            try {
                (web.parent as? android.view.ViewGroup)?.removeView(web)
                web.stopLoading()
                web.destroy()
            } catch (e: Exception) { }
        }
        try { stopService(Intent(this, PlaybackService::class.java)) } catch (e: Exception) { }
        super.onDestroy()
    }

    private fun showYouTube(watchUrl: String) {
        // YouTube downloads turned off
        toast("YouTube download is not available in this app.")
    }

    /** Same dark page as the normal download page: picture, title, quality cards and a Download button. */
    private fun showYtQuality(title: String, thumbUrl: String, opts: List<YtOption>) {
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        val cBg = Color.parseColor("#000000")
        val cCard = Color.parseColor("#1C1C1E")
        val cSel = Color.parseColor("#12301F")
        val cAccent = Color.parseColor("#34C759")
        val cSub = Color.parseColor("#8E8E93")
        val d = android.app.Dialog(this, android.R.style.Theme_Material_NoActionBar)

        val backBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_back)
            setColorFilter(Color.parseColor("#FFFFFF"))
            contentDescription = "Back"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(Color.parseColor("#2C2C2E"), 14f)
            setOnClickListener { d.dismiss() }
        }
        val barTitle = TextView(this).apply {
            text = "Download"
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER_VERTICAL
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(backBtn, LinearLayout.LayoutParams(px(40), px(40)).apply { setMargins(px(4), 0, px(10), 0) })
            addView(barTitle, LinearLayout.LayoutParams(0, px(42), 1f))
        }

        val img = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = rounded(Color.parseColor("#2C2C2E"), 20f)
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
            clipToOutline = true
        }
        val cap = TextView(this).apply {
            text = title
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setPadding(px(2), px(16), px(2), px(8))
        }
        val pills = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (t in listOf("YouTube", "${opts.size} qualities")) {
            pills.addView(TextView(this).apply {
                text = t
                textSize = 12f
                setTextColor(Color.WHITE)
                setPadding(px(12), px(5), px(12), px(5))
                background = rounded(cCard, 26f)
            }, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                rightMargin = px(8)
            })
        }
        val lbl = TextView(this).apply {
            text = "SELECT QUALITY"
            textSize = 12f
            setTextColor(cSub)
            letterSpacing = 0.1f
            setPadding(px(2), px(22), px(2), px(8))
        }

        val vOpts = opts.filter { it.video != null }
        val aOpts = opts.filter { it.video == null }
        var cur = if (vOpts.isNotEmpty()) vOpts else aOpts
        var sel = 0
        val qBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val tabs = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        lateinit var draw: () -> Unit
        fun drawTabs() {
            tabs.removeAllViews()
            if (vOpts.isEmpty() || aOpts.isEmpty()) return
            listOf("Video" to vOpts, "Audio only" to aOpts).forEach { (t, list) ->
                val on = cur === list
                tabs.addView(TextView(this).apply {
                    text = t
                    textSize = 14f
                    gravity = Gravity.CENTER
                    setTextColor(Color.WHITE)
                    setTypeface(typeface, android.graphics.Typeface.BOLD)
                    background = if (on) rounded(cAccent, 16f) else rounded(cCard, 16f)
                    setOnClickListener { cur = list; sel = 0; drawTabs(); draw() }
                }, LinearLayout.LayoutParams(0, px(34), 1f).apply { rightMargin = px(8) })
            }
        }
        drawTabs()
        draw = {
            qBox.removeAllViews()
            cur.forEachIndexed { i, o ->
                val on = i == sel
                qBox.addView(TextView(this).apply {
                    text = if (i == 0) o.label + "  •  Highest" else o.label
                    textSize = 15f
                    setTextColor(if (on) Color.WHITE else Color.parseColor("#E5E5EA"))
                    setPadding(px(16), px(14), px(16), px(14))
                    background = if (on) rounded(cSel, 16f, cAccent, 1.5f) else rounded(cCard, 16f)
                    setOnClickListener { sel = i; draw() }
                }, LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = px(8)
                })
            }
        }
        draw()

        val dlb = TextView(this).apply {
            text = "Download"
            textSize = 15f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER
            background = rounded(cAccent, 18f)
            setOnClickListener {
                d.dismiss()
                startYtDownload(title, thumbUrl, cur[sel.coerceIn(0, cur.size - 1)])
            }
        }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(16), px(4), px(16), px(16))
            addView(img, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(168)))
            addView(cap)
            addView(pills)
            addView(lbl)
            addView(tabs, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = px(10)
            })
            addView(qBox)
        }
        val scroll = ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            addView(col)
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(bar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(dlb, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, px(45)).apply {
                setMargins(px(16), px(8), px(16), px(16))
            })
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }
        d.setContentView(root)
        d.show()
        thread {
            val bmp = YouTube.fetchBitmap(thumbUrl)
            if (bmp != null) ui { img.setImageBitmap(bmp) }
        }
    }

    private fun yp(dl: Dl, pct: Int, t: String, done: Long = -1L) {
        dl.checkpoint()
        var changed = false
        if (done >= 0) changed = dl.feed(done) else dl.speed = ""
        // update only when the percent or speed really changes (avoids spamming notifications)
        if (!changed && pct == dl.percent && dl.state == 0 && pct >= 0) return
        dl.percent = pct
        dl.base = t
        val full = if (dl.speed.isNotEmpty()) "$t • ${dl.speed}" else t
        dl.text = full
        refreshStatus()
        getSystemService(NotificationManager::class.java)
            .notify(KeepAliveService.ID, KeepAliveService.build(applicationContext, "$full $pct%", true))
    }

    private fun startYtDownload(title: String, thumbUrl: String, o: YtOption) {
        val dk = "yt|" + thumbUrl + "|" + o.label
        if (!activeKeys.add(dk)) {
            toast("This video is already downloading")
            return
        }
        val dl = Dl(title)
        dl.thumb = thumbUrl
        dl.sub = o.label
        dl.folder = if (o.video == null) "Audio" else "YouTube"
        dl.retry = { startYtDownload(title, thumbUrl, o) }
        downloads.add(dl)
        refreshStatus()
        if (active.getAndIncrement() == 0) {
            startForegroundService(Intent(this, KeepAliveService::class.java))
        }
        thread {
            val tmp = ArrayList<File>()
            var gotSlot = false
            try {
                waitSlot(dl)
                gotSlot = true
                withRetry(dl) {
                val stamp = System.nanoTime()
                val safe = safeFileName(title, 80, "youtube")
                val result: File
                if (o.video != null && o.audio != null) {
                    val vf = File(cacheDir, "yt_v_$stamp"); tmp.add(vf)
                    val af = File(cacheDir, "yt_a_$stamp"); tmp.add(af)
                    // video and audio are downloaded at the same time (each one with many parts)
                    val vd = AtomicLong(0); val vt = AtomicLong(0)
                    val ad = AtomicLong(0); val atot = AtomicLong(0)
                    fun report() {
                        val d = vd.get() + ad.get()
                        val t = vt.get() + atot.get()
                        yp(dl, if (t > 0) (d * 96 / t).toInt() else 0, "Downloading video + audio", d)
                    }
                    val aErr = AtomicReference<Throwable?>(null)
                    val audioThread = thread {
                        try {
                            YouTube.fetchTo(o.audio.content, af) { d, t -> ad.set(d); atot.set(t); report() }
                        } catch (e: Throwable) {
                            aErr.set(e)
                        }
                    }
                    var vErr: Throwable? = null
                    try {
                        YouTube.fetchTo(o.video.content, vf) { d, t -> vd.set(d); vt.set(t); report() }
                    } catch (e: Throwable) {
                        vErr = e
                        aErr.compareAndSet(null, DlCancelled().takeIf { dl.cancelled })
                    }
                    audioThread.join()
                    val err = vErr ?: aErr.get()
                    if (err != null) throw (if (err is DlCancelled || aErr.get() is DlCancelled) DlCancelled() else err)
                    yp(dl, 98, "Merging video + audio")
                    result = File(cacheDir, "yt_o_$stamp.mp4"); tmp.add(result)
                    YouTube.mux(vf, af, result)
                } else {
                    val src = (o.video?.content ?: o.audio!!.content)
                    result = File(cacheDir, "yt_s_$stamp"); tmp.add(result)
                    YouTube.fetchTo(src, result) { d, t ->
                        val p = if (t > 0) (d * 97 / t).toInt() else 0
                        yp(dl, p, "Downloading", d)
                    }
                }
                yp(dl, 99, "Saving")
                result.inputStream().use { inp ->
                    createOut(o.ext, o.mime, safe, dl).use { out -> inp.copyTo(out, 1048576) }
                }
                }
                dl.percent = 100
                dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
                dl.state = 1
                notifyDone("Download complete: ${title.take(50)}", dl)
            } catch (e: DlCancelled) {
                removePartial(dl)
                Store.downloads.remove(dl)
            } catch (e: Throwable) {
                val m = Err.text(applicationContext, e)
                removePartial(dl)
                dl.text = "Failed. $m"
                dl.state = 2
                notifyDone("Download failed. $m")
                ui { toast(m) }
            } finally {
                tmp.forEach { it.delete() }
                if (gotSlot) Store.slots.release()
                activeKeys.remove(dk)
                refreshStatus()
                if (active.decrementAndGet() == 0) {
                    stopService(Intent(applicationContext, KeepAliveService::class.java))
                }
            }
        }
    }

    /** Sound only: downloads the video into the cache, pulls the sound out of it and saves it as .m4a. */
    private fun startAudioDownload(v: Video, title: String) {
        val dk = "audio|" + normKey(v.url)
        if (!activeKeys.add(dk)) {
            toast("This is already downloading")
            return
        }
        val dl = Dl(title.take(80))
        dl.sub = "Audio (M4A)"
        dl.folder = "Audio"
        dl.retry = { startAudioDownload(v, title) }
        downloads.add(dl)
        refreshStatus()
        if (active.getAndIncrement() == 0) {
            startForegroundService(Intent(this, KeepAliveService::class.java))
        }
        thread {
            val tmp = ArrayList<File>()
            var gotSlot = false
            try {
                waitSlot(dl)
                gotSlot = true
                withRetry(dl) {
                    val stamp = System.nanoTime()
                    val safe = safeFileName(title, 60, "audio")
                    val src = File(cacheDir, "au_$stamp")
                    tmp.add(src)
                    if (isHls(v)) downloadHls(v, dl, null, src)
                    else src.outputStream().use { o -> pipe(v.url, v.referer, o, dl) }
                    yp(dl, 97, "Taking the sound out")
                    val outF = File(cacheDir, "au_$stamp.m4a")
                    tmp.add(outF)
                    AudioTools.extract(src, outF) { dl.checkpoint() }
                    yp(dl, 99, "Saving")
                    outF.inputStream().use { inp ->
                        createOut("m4a", "audio/mp4", safe, dl).use { out -> inp.copyTo(out, 1048576) }
                    }
                    Unit
                }
                dl.percent = 100
                dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
                dl.state = 1
                notifyDone("Download complete: ${title.take(50)}", dl)
            } catch (e: DlCancelled) {
                removePartial(dl)
                Store.downloads.remove(dl)
            } catch (e: Throwable) {
                val m = Err.text(applicationContext, e)
                removePartial(dl)
                dl.text = "Failed. $m"
                dl.state = 2
                notifyDone("Download failed. $m")
                ui { toast(m) }
            } finally {
                tmp.forEach { it.delete() }
                if (gotSlot) Store.slots.release()
                activeKeys.remove(dk)
                refreshStatus()
                if (active.decrementAndGet() == 0) {
                    stopService(Intent(applicationContext, KeepAliveService::class.java))
                }
            }
        }
    }

    /** Photo post (pictures + song): mode 0 = slideshow video, 1 = photos only, 2 = music only. */
    private fun startSlideDownload(s: Slide, mode: Int) {
        val dk = "slide|" + s.images[0] + "|" + mode
        if (!activeKeys.add(dk)) {
            toast("This is already downloading")
            return
        }
        val dl = Dl(s.title.take(80))
        dl.thumb = s.images[0]
        dl.sub = when (mode) { 0 -> "Slideshow MP4"; 1 -> "Photos"; else -> "Music" }
        dl.folder = siteFolder(s.referer)
        dl.retry = { startSlideDownload(s, mode) }
        downloads.add(dl)
        refreshStatus()
        if (active.getAndIncrement() == 0) {
            startForegroundService(Intent(this, KeepAliveService::class.java))
        }
        thread {
            val tmp = ArrayList<File>()
            var gotSlot = false
            try {
                waitSlot(dl)
                gotSlot = true
                withRetry(dl) {
                    val stamp = System.nanoTime()
                    val safe = safeFileName(s.title, 60, "photos")
                    val wantPhotos = mode != 2
                    val wantMusic = mode != 1 && s.music.isNotEmpty()
                    if (mode == 2 && s.music.isEmpty()) throw Exception("This post has no music")
                    val photoShare = if (mode == 0) 30 else 95

                    val photos = ArrayList<File>()
                    val gotBytes = AtomicLong(0)
                    fun mbText(): String {
                        val g = gotBytes.get()
                        return if (s.bytes > 0) String.format("%.1f / %.1f MB", g / 1048576.0, maxOf(s.bytes, g) / 1048576.0)
                        else String.format("%.1f MB", g / 1048576.0)
                    }
                    if (wantPhotos) {
                        val pool = java.util.concurrent.Executors.newFixedThreadPool(minOf(6, s.images.size))
                        try {
                            val futs = s.images.mapIndexed { i, u ->
                                val f = File(cacheDir, "ss_${stamp}_$i")
                                tmp.add(f)
                                pool.submit(java.util.concurrent.Callable {
                                    var last: Exception? = null
                                    for (attempt in 1..2) {
                                        val co = CountOut(f.outputStream(), gotBytes)
                                        try {
                                            co.use { o -> pipe(u, s.referer, o) }
                                            last = null
                                            break
                                        } catch (e: Exception) {
                                            gotBytes.addAndGet(-co.mine)
                                            last = e
                                        }
                                    }
                                    if (last != null) throw last
                                    f
                                })
                            }
                            futs.forEachIndexed { i, fu ->
                                dl.checkpoint()
                                while (true) {
                                    try {
                                        photos.add(fu.get(300, java.util.concurrent.TimeUnit.MILLISECONDS))
                                        break
                                    } catch (e: java.util.concurrent.TimeoutException) {
                                        dl.checkpoint()
                                        progress(dl, "Downloading photos ${i + 1}/${s.images.size}  •  ${mbText()}")
                                    } catch (e: java.util.concurrent.ExecutionException) {
                                        throw Exception(e.cause?.message ?: "Photo download failed")
                                    }
                                }
                                yp(dl, (i + 1) * photoShare / s.images.size, "Downloading photos ${i + 1}/${s.images.size}  •  ${mbText()}")
                            }
                        } finally {
                            pool.shutdownNow()
                        }
                    }
                    var audio: File? = null
                    if (wantMusic) {
                        val f = File(cacheDir, "ss_${stamp}_music")
                        tmp.add(f)
                        try {
                            f.outputStream().use { o -> pipe(s.music, s.referer, o) }
                            audio = f
                        } catch (e: DlCancelled) {
                            throw e
                        } catch (e: Exception) {
                            if (mode == 2) throw e   // a video without music is still fine
                        }
                        yp(dl, if (mode == 2) 90 else 33, "Downloading music")
                    }

                    fun savePhotos() {
                        var saved = 0
                        photos.forEachIndexed { i, f ->
                            dl.checkpoint()
                            val h = ByteArray(12)
                            val n = f.inputStream().use { it.read(h) }
                            fun b(k: Int) = if (k < n) h[k].toInt() and 0xFF else -1
                            val kind = when {
                                b(0) == 0xFF && b(1) == 0xD8 -> "jpg"
                                b(0) == 0x89 && b(1) == 0x50 && b(2) == 0x4E && b(3) == 0x47 -> "png"
                                n >= 12 && String(h, 0, 4, Charsets.ISO_8859_1) == "RIFF" &&
                                    String(h, 8, 4, Charsets.ISO_8859_1) == "WEBP" -> "webp"
                                else -> ""
                            }
                            if (kind.isNotEmpty()) {
                                // original picture, no re-compression, so no quality loss
                                val mime = if (kind == "jpg") "image/jpeg" else "image/$kind"
                                f.inputStream().use { inp ->
                                    createOut(kind, mime, "${safe}_${i + 1}", dl).use { out -> inp.copyTo(out, 1048576) }
                                }
                                saved++
                            } else {
                                val bmp = BitmapFactory.decodeFile(f.path)
                                if (bmp != null) {
                                    createOut("jpg", "image/jpeg", "${safe}_${i + 1}", dl).use { out ->
                                        bmp.compress(Bitmap.CompressFormat.JPEG, 95, out)
                                    }
                                    bmp.recycle()
                                    saved++
                                }
                            }
                        }
                        if (saved == 0) throw Exception("Could not save the photos (unsupported picture format)")
                    }
                    fun saveMusic(f: File) {
                        val head = ByteArray(12)
                        val n = f.inputStream().use { it.read(head) }
                        val isM4a = n >= 8 && String(head, 4, 4, Charsets.ISO_8859_1) == "ftyp"
                        val ext = if (isM4a) "m4a" else "mp3"
                        val mime = if (isM4a) "audio/mp4" else "audio/mpeg"
                        f.inputStream().use { inp -> createOut(ext, mime, safe, dl).use { out -> inp.copyTo(out, 1048576) } }
                    }

                    when (mode) {
                        0 -> {
                            val outF = File(cacheDir, "ss_${stamp}.mp4")
                            tmp.add(outF)
                            var made = false
                            try {
                                yp(dl, 35, "Making the video")
                                Slideshow.build(photos, audio, outF, cacheDir, { dl.checkpoint() }) { p ->
                                    yp(dl, 35 + p * 60 / 100, "Making the video")
                                }
                                made = true
                            } catch (e: DlCancelled) {
                                throw e
                            } catch (e: Exception) {
                                // this phone cannot make the video: keep the pictures and the song instead
                                dl.sub = "Photos + music"
                                yp(dl, 96, "Saving photos and music")
                                savePhotos()
                                audio?.let { saveMusic(it) }
                            }
                            if (made) {
                                yp(dl, 99, "Saving")
                                outF.inputStream().use { inp ->
                                    createOut("mp4", "video/mp4", safe, dl).use { out -> inp.copyTo(out, 1048576) }
                                }
                            }
                        }
                        1 -> {
                            yp(dl, 97, "Saving photos")
                            savePhotos()
                        }
                        else -> {
                            yp(dl, 97, "Saving music")
                            saveMusic(audio ?: throw Exception("Could not download the music"))
                        }
                    }
                    Unit
                }
                dl.percent = 100
                dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
                dl.state = 1
                notifyDone("Download complete: ${s.title.take(50)}", dl)
            } catch (e: DlCancelled) {
                removePartial(dl)
                Store.downloads.remove(dl)
            } catch (e: Throwable) {
                val m = Err.text(applicationContext, e)
                removePartial(dl)
                dl.text = "Failed. $m"
                dl.state = 2
                notifyDone("Download failed. $m")
                ui { toast(m) }
            } finally {
                tmp.forEach { it.delete() }
                if (gotSlot) Store.slots.release()
                activeKeys.remove(dk)
                refreshStatus()
                if (active.decrementAndGet() == 0) {
                    stopService(Intent(applicationContext, KeepAliveService::class.java))
                }
            }
        }
    }

    private fun key(v: Video): Double {
        val i = infos[v.url] ?: return -1.0
        return when {
            i.dur > 0 -> i.dur
            i.size > 0 -> i.size / 250_000.0   // ~2 Mbit/s -> rough seconds
            else -> -1.0
        }
    }

    private fun fmtDur(s: Double): String {
        val t = s.toInt()
        return if (t >= 3600) String.format("%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
        else String.format("%d:%02d", t / 60, t % 60)
    }

    /**
     * Nothing caught while the page played (streams in pieces, blob: players, players inside a frame...):
     * the page goes through the full engine instead: yt-dlp (1800+ sites and a general page reader, with the
     * browser's login), then the page reader and cobalt. A player inside a frame (embed) is tried first.
     */
    private fun deepScan() {
        val page = web.url ?: return
        if (!page.startsWith("http")) { toast("Open a page with a video first"); return }
        val js = "(function(){var a=[];document.querySelectorAll('iframe').forEach(function(f){var s=f.src||'';" +
            "var r=f.getBoundingClientRect();if(/^https?:/.test(s)&&r.width>200&&r.height>120&&/(embed|player|video|watch|vid|stream)/i.test(s))a.push(s)});" +
            "return JSON.stringify(a.slice(0,3));})()"
        web.evaluateJavascript(js) { res ->
            val frames = try {
                val j = org.json.JSONArray(org.json.JSONTokener(res).nextValue() as String)
                (0 until j.length()).map { j.getString(it) }
            } catch (e: Exception) { emptyList() }
            val pageHost = Uri.parse(page).host ?: ""
            // a video player from another site inside this page: that player's own link reads best
            val frame = frames.firstOrNull { (Uri.parse(it).host ?: "") != pageHost }
            openPaste(frame ?: page)
        }
    }

    private fun showList() {
        YouTube.videoUrl(web.url)?.let { showYouTube(it); return }
        // big video sites: the full engine gives every quality (1080p...) and the fastest download
        val h = (Uri.parse(web.url ?: "").host ?: "").lowercase()
        if (YtDlp.isTube(h) && (web.url ?: "").let { it.contains("view_video") || it.contains("/video") || it.contains("viewkey") || it.matches(Regex(".*/[0-9]{4,}.*")) }) {
            openPaste(web.url!!)
            return
        }
        val snap = visible()
        if (snap.isEmpty()) {
            deepScan()
            return
        }
        grabPoster()
        if (snap.size == 1) {
            openDetail(snap[0])
            return
        }
        val shown = ArrayList(snap)
        fun resort() {
            shown.removeAll { isTiny(it) }
            shown.sortByDescending { key(it) }
            // hide short clips (ads) when a much longer main video exists
            if (shown.size > 1) {
                val first = shown[0]
                val top = key(first)
                if (top > 0) shown.retainAll { it === first || !(key(it) in 0.0..60.0 && top >= key(it) * 3) }
            }
        }
        val dp = resources.displayMetrics.density
        fun px(x: Int) = (x * dp).toInt()
        val cCard = Color.parseColor("#1C1C1E")
        val cAccent = Color.parseColor("#34C759")
        val cSub = Color.parseColor("#8E8E93")
        val listAdapter = object : BaseAdapter() {
            override fun getCount() = shown.size
            override fun getItem(i: Int) = shown[i]
            override fun getItemId(i: Int) = i.toLong()
            override fun getView(i: Int, cv: View?, parent: ViewGroup?): View {
                val v = shown[i]
                val info = infos[v.url]
                val img = ImageView(this@MainActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    background = rounded(Color.parseColor("#2C2C2E"), 14f)
                    outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
                    clipToOutline = true
                }
                (thumbs[v.url] ?: posterBmp)?.let { img.setImageBitmap(it) }
                val meta = ArrayList<String>()
                meta.add(if (isHls(v)) "M3U8" else "MP4")
                if (info != null && info.size > 0) meta.add(String.format("%.1f MB", info.size / 1048576.0))
                if (info != null && info.dur > 0) meta.add(fmtDur(info.dur))
                val main = shown.size > 1 && i == 0 && key(shown[0]) > 0
                val col = LinearLayout(this@MainActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(px(12), 0, 0, 0)
                    if (main) addView(TextView(this@MainActivity).apply {
                        text = "Main video (longest)"
                        textSize = 12f
                        setTextColor(cAccent)
                        setTypeface(typeface, android.graphics.Typeface.BOLD)
                    })
                    addView(TextView(this@MainActivity).apply {
                        text = meta.joinToString(" • ")
                        textSize = 15f
                        setTextColor(Color.WHITE)
                    })
                    addView(TextView(this@MainActivity).apply {
                        val note = when {
                            thumbs.containsKey(v.url) -> ""
                            thumbFailed.contains(v.url) -> "  (no preview)"
                            else -> "  (loading preview...)"
                        }
                        text = (Uri.parse(v.url).lastPathSegment ?: v.url).take(34) + note
                        textSize = 12f
                        setTextColor(cSub)
                        maxLines = 1
                        ellipsize = android.text.TextUtils.TruncateAt.END
                    })
                }
                return LinearLayout(this@MainActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(14), px(10), px(14), px(10))
                    addView(img, LinearLayout.LayoutParams(px(90), px(51)))
                    addView(col, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                }
            }
        }
        val d = android.app.Dialog(this)
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        val lv = ListView(this).apply {
            adapter = listAdapter
            divider = android.graphics.drawable.ColorDrawable(Color.parseColor("#38383A"))
            dividerHeight = 1
            selector = android.graphics.drawable.ColorDrawable(Color.parseColor("#12301F"))
        }
        val titleTv = TextView(this).apply {
            text = "Choose a video to download"
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setPadding(px(20), px(18), px(8), px(12))
        }
        val gearBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_settings)
            setColorFilter(Color.parseColor("#8E8E93"))
            contentDescription = "Settings"
            scaleType = ImageView.ScaleType.CENTER
            setOnClickListener { showSettingsDialog() }
        }
        val titleRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(titleTv, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(gearBtn, LinearLayout.LayoutParams(px(38), px(38)).apply { rightMargin = px(10) })
        }
        val closeBtn = TextView(this).apply {
            text = "Close"
            textSize = 14f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            background = rounded(Color.parseColor("#38383A"), 16f)
            setOnClickListener { d.dismiss() }
        }
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(Color.parseColor("#111113"), 22f)
            addView(titleRow)
            addView(lv, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(80)))
            // the caught links may be small copies: the full engine reads the page itself (every quality)
            addView(TextView(this@MainActivity).apply {
                text = "Find all qualities (deep engine)"
                textSize = 14f
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                setTypeface(typeface, android.graphics.Typeface.BOLD)
                background = rounded(cAccent, 16f)
                setOnClickListener { d.dismiss(); deepScan() }
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(40)).apply {
                setMargins(px(16), px(12), px(16), 0)
            })
            addView(closeBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(40)).apply {
                setMargins(px(16), px(8), px(16), px(16))
            })
        }
        // keep the list shorter than the screen so the Close button is always visible
        fun fitList() {
            val maxH = (resources.displayMetrics.heightPixels * 0.55).toInt()
            val want = (shown.size * px(85)).coerceAtLeast(px(85))
            val lp = lv.layoutParams
            lp.height = minOf(want, maxH)
            lv.layoutParams = lp
        }
        fitList()
        lv.setOnItemClickListener { _, _, i, _ ->
            d.dismiss()
            openDetail(shown[i])
        }
        val myCb: () -> Unit = { resort(); listAdapter.notifyDataSetChanged(); fitList() }
        thumbCb = myCb
        d.setOnDismissListener { if (thumbCb === myCb) thumbCb = null }
        d.setContentView(card)
        d.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        d.window?.setLayout((resources.displayMetrics.widthPixels * 0.92).toInt(),
            android.view.WindowManager.LayoutParams.WRAP_CONTENT)
        d.show()

        for (v in snap) {
            val info = infos.getOrPut(v.url) { VInfo() }
            if (!thumbLoading.add(v.url)) continue
            thumbFailed.remove(v.url)
            thread {
                if (info.size < 0 && info.dur < 0) {
                    probe(v, info)
                    ui { thumbCb?.invoke() }
                }
                if (!thumbs.containsKey(v.url)) {
                    val bmp = makeThumb(v, info)
                    if (bmp != null) thumbs[v.url] = bmp else thumbFailed.add(v.url)
                }
                thumbLoading.remove(v.url)
                ui { thumbCb?.invoke() }
            }
        }
    }

    private fun refreshStatus() {
        ui {
            val n = downloads.count { it.state == 0 }
            val first = downloads.firstOrNull { it.state == 0 }
            status.text = if (n > 0) (if (first != null && first.paused) "Paused: $n" else "Downloading: $n") + (if (first != null && first.percent >= 0) " • ${first.percent}%" else "") +
                (if (first != null && first.speed.isNotEmpty()) " • ${first.speed}" else "") else ""
            status.visibility = if (n > 0) View.VISIBLE else View.GONE
        }
    }

    private fun parseVariants(master: String, base: String): List<Variant> {
        val lines = master.lines()
        val out = ArrayList<Variant>()
        for (i in lines.indices) {
            val l = lines[i]
            if (!l.startsWith("#EXT-X-STREAM-INF")) continue
            val bw = Regex("BANDWIDTH=(\\d+)").find(l)?.groupValues?.get(1)?.toLong() ?: 0L
            val res = Regex("RESOLUTION=(\\d+)x(\\d+)").find(l)
            val next = lines.drop(i + 1).firstOrNull { it.isNotBlank() && !it.startsWith("#") } ?: continue
            val q = if (res != null) res.groupValues[2] + "p" else "Auto"
            out.add(Variant(q + " (" + (bw / 1000) + " kbps)", bw, resolve(base, next.trim())))
        }
        return out.sortedByDescending { it.bw }
    }

    private fun rounded(fill: Int, radiusDp: Float, stroke: Int = 0, strokeDp: Float = 0f): android.graphics.drawable.GradientDrawable {
        val dp = resources.displayMetrics.density
        return android.graphics.drawable.GradientDrawable().apply {
            setColor(fill)
            cornerRadius = radiusDp * dp
            if (stroke != 0) setStroke((strokeDp * dp).toInt().coerceAtLeast(1), stroke)
        }
    }

    /** Full-screen page: thumbnail + caption in the middle, quality cards, Download button at the bottom. */
    private fun openDetail(v: Video) {
        val dp = resources.displayMetrics.density
        fun px(x: Int) = (x * dp).toInt()
        val cBg = Color.parseColor("#000000")
        val cCard = Color.parseColor("#1C1C1E")
        val cSel = Color.parseColor("#12301F")
        val cAccent = Color.parseColor("#34C759")
        val cSub = Color.parseColor("#8E8E93")
        val title = (web.title ?: "").trim()
            .ifEmpty { Uri.parse(v.url).lastPathSegment ?: "video" }.take(120)
        val info = infos.getOrPut(v.url) { VInfo() }
        val d = android.app.Dialog(this, android.R.style.Theme_Material_NoActionBar)

        // top bar
        val backBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_back)
            setColorFilter(Color.parseColor("#FFFFFF"))
            contentDescription = "Back"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(Color.parseColor("#2C2C2E"), 14f)
            setOnClickListener { d.dismiss() }
        }
        val barTitle = TextView(this).apply {
            text = "Download"
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER_VERTICAL
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(backBtn, LinearLayout.LayoutParams(px(40), px(40)).apply { setMargins(px(4), 0, px(10), 0) })
            addView(barTitle, LinearLayout.LayoutParams(0, px(42), 1f))
        }

        // thumbnail (rounded)
        val img = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = rounded(Color.parseColor("#2C2C2E"), 20f)
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
            clipToOutline = true
        }
        (thumbs[v.url] ?: posterBmp)?.let { img.setImageBitmap(it) }
        val thumbBox = FrameLayout(this).apply {
            addView(img, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        // the video itself: auto plays, double tap = +/-10s, hold = 2x, button = full screen
        var fs = false
        var setFullscreen: (Boolean) -> Unit = { }
        val player = PreviewPlayer(
            this, v.url,
            mapOf("Referer" to v.referer, "User-Agent" to web.settings.userAgentString),
            img
        ) { setFullscreen(!fs) }
        thumbBox.addView(player, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))

        val cap = TextView(this).apply {
            text = title
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setPadding(px(2), px(16), px(2), px(8))
        }

        // info pills
        val pills = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        fun pill(t: String) = TextView(this).apply {
            text = t
            textSize = 12f
            setTextColor(Color.WHITE)
            setPadding(px(12), px(5), px(12), px(5))
            background = rounded(cCard, 26f)
        }
        fun refreshMeta() {
            pills.removeAllViews()
            val items = ArrayList<String>()
            items.add(if (isHls(v)) "M3U8" else "MP4")
            if (info.size > 0) items.add(String.format("%.1f MB", info.size / 1048576.0))
            if (info.dur > 0) items.add(fmtDur(info.dur))
            for (t in items) pills.addView(pill(t), LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                rightMargin = px(8)
            })
        }
        refreshMeta()

        val lbl = TextView(this).apply {
            text = "SELECT QUALITY"
            textSize = 12f
            setTextColor(cSub)
            letterSpacing = 0.1f
            setPadding(px(2), px(22), px(2), px(8))
        }

        // quality cards
        var hlsOpts: List<QOpt> = emptyList()
        var hlsDone = !isHls(v)
        var extras: List<QOpt> = emptyList()
        var ytInfo: YtDlp.Info? = null
        var opts: List<QOpt> = emptyList()
        var selIdx = 0
        val qBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val dlb = TextView(this).apply {
            text = "Download"
            textSize = 15f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER
            background = rounded(cAccent, 18f)
        }
        fun drawCards(labels: List<String>) {
            qBox.removeAllViews()
            labels.forEachIndexed { i, l ->
                val on = i == selIdx
                val card = TextView(this).apply {
                    text = l
                    textSize = 15f
                    setTextColor(if (on) Color.WHITE else Color.parseColor("#E5E5EA"))
                    setPadding(px(16), px(14), px(16), px(14))
                    background = if (on) rounded(cSel, 16f, cAccent, 1.5f) else rounded(cCard, 16f)
                    setOnClickListener {
                        selIdx = i
                        drawCards(labels)
                    }
                }
                qBox.addView(card, LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = px(8)
                })
            }
        }
        fun cardText(i: Int, o: QOpt): String {
            var l = o.q
            val mb = when (o.kind) {
                0 -> if (info.dur > 0 && o.bw > 0) o.bw / 8.0 * info.dur / 1048576.0 else -1.0
                2 -> if (info.size > 0) info.size / 1048576.0 else -1.0
                else -> if (o.size > 0) o.size / 1048576.0 else -1.0
            }
            if (mb > 0) l += if (o.kind == 0) String.format("  •  ~%.0f MB", mb) else String.format("  •  %.1f MB", mb)
            if (i == 0 && opts.size > 1 && o.height > 0) l += "  •  Highest"
            return l
        }
        /** Puts every known quality (HLS qualities, files found in the page, the detected file) in one list. */
        fun rebuild() {
            val list = ArrayList<QOpt>()
            list.addAll(hlsOpts)
            if (!isHls(v)) {
                val h = heightOf(v.url)
                list.add(QOpt(if (h > 0) "${h}p" else "Original quality", 2, v.url, h))
            } else if (hlsDone && hlsOpts.isEmpty()) {
                list.add(QOpt("Original quality", 2, v.url, 0))
            }
            list.addAll(extras)
            ytInfo?.let { yi -> yi.fmts.forEach { f ->
                list.add(QOpt(f.label + "  •  yt-dlp", 3, "", f.height).also { q -> q.ytFmt = f; q.size = f.size })
            } }
            opts = list.sortedWith(compareByDescending<QOpt> {
                if (it.kind == 2 && it.height == 0) Int.MAX_VALUE else it.height
            })
            selIdx = selIdx.coerceIn(0, (opts.size - 1).coerceAtLeast(0))
            drawCards(if (opts.isEmpty()) listOf("Loading qualities...") else opts.mapIndexed { i, o -> cardText(i, o) })
        }
        rebuild()

        // a video found on a page (Google results...): yt-dlp also looks at the page and adds its qualities to the list
        val pageU = web.url ?: ""
        val pageHost = (Uri.parse(pageU).host ?: "").lowercase()
        if (pageU.startsWith("http") && !pageHost.contains("youtube.com") && !pageHost.contains("youtu.be")) {
            thread {
                val yi = try { YtDlp.info(applicationContext, pageU, pageHost, !YtDlp.supports(pageHost), 40) } catch (e: Throwable) { null }
                if (yi != null) ui { if (d.isShowing) { ytInfo = yi; rebuild() } }
            }
        }

        dlb.setOnClickListener {
            d.dismiss()
            val o = opts.getOrNull(selIdx)
            when {
                o != null && o.kind == 3 -> {
                    val yf = o.ytFmt
                    val yi3 = ytInfo
                    if (yf != null && yi3 != null) startYtDlpDownload(pageU, yi3, yf.selector, yf.label, false, yf)
                    else startDownload(v, null, null, title)
                }
                o == null -> startDownload(v, null, null, title)
                o.kind == 0 -> startDownload(v, o.url, o.q, title)
                o.kind == 1 -> startDownload(Video(o.url, v.referer), null, o.q, title)
                else -> startDownload(v, null, null, title)
            }
        }

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(16), px(4), px(16), px(16))
            addView(thumbBox, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(168)))
            addView(cap)
            addView(pills)
            addView(lbl)
            addView(qBox)
        }
        val scroll = ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            addView(col)
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(bar, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(scroll, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(dlb, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, px(45)).apply {
                setMargins(px(16), px(8), px(16), px(16))
            })
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }
        val myCb: () -> Unit = {
            (thumbs[v.url] ?: posterBmp)?.let { img.setImageBitmap(it) }
            refreshMeta()
        }
        thumbCb = myCb
        setFullscreen = { on ->
            fs = on
            player.setFullscreenIcon(on)
            val vis = if (on) View.GONE else View.VISIBLE
            bar.visibility = vis
            dlb.visibility = vis
            cap.visibility = vis
            pills.visibility = vis
            lbl.visibility = vis
            qBox.visibility = vis
            col.setPadding(if (on) 0 else px(16), if (on) 0 else px(4), if (on) 0 else px(16), if (on) 0 else px(16))
            scroll.isFillViewport = on
            col.layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                if (on) FrameLayout.LayoutParams.MATCH_PARENT else FrameLayout.LayoutParams.WRAP_CONTENT)
            val tl = thumbBox.layoutParams as LinearLayout.LayoutParams
            tl.height = if (on) LinearLayout.LayoutParams.MATCH_PARENT else px(168)
            thumbBox.layoutParams = tl
            requestedOrientation = if (on) android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                else android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            d.window?.let { w ->
                val c = androidx.core.view.WindowCompat.getInsetsController(w, root)
                if (on) c.hide(WindowInsetsCompat.Type.systemBars()) else c.show(WindowInsetsCompat.Type.systemBars())
            }
            root.requestLayout()
        }
        d.setOnKeyListener { _, key, ev ->
            if (key == android.view.KeyEvent.KEYCODE_BACK && fs) {
                if (ev.action == android.view.KeyEvent.ACTION_UP) setFullscreen(false)
                true
            } else false
        }
        d.setOnDismissListener {
            if (thumbCb === myCb) thumbCb = null
            player.release()
            if (fs) setFullscreen(false)
        }
        d.setContentView(root)
        d.show()
        grabPoster()

        // 1) preview image on its own thread so it never delays the quality list
        thread {
            if (!thumbs.containsKey(v.url)) {
                val bmp = makeThumb(v, info)
                if (bmp != null) {
                    thumbs[v.url] = bmp
                    ui { thumbCb?.invoke() }
                }
            }
        }
        // 2) HLS qualities first (one small request, usually cached), sizes are added afterwards
        thread {
            if (isHls(v)) {
                val vars = try {
                    val t = plText[v.url] ?: fetchText(v.url, v.referer).also { plText[v.url] = it }
                    if (t.contains("#EXT-X-STREAM-INF")) parseVariants(t, v.url) else emptyList()
                } catch (e: Exception) {
                    emptyList()
                }
                ui {
                    hlsOpts = vars.map { QOpt(it.label, 0, it.url, heightOf(it.label), it.bw) }
                    hlsDone = true
                    rebuild()
                }
            }
            // duration / size, then redraw the same list with the sizes in it
            if (info.size < 0 && info.dur < 0) probe(v, info)
            ui {
                rebuild()
                refreshMeta()
            }
        }
        // 3) other qualities the page offers (other mp4 / m3u8 files, <source> tags)
        scanPage(v) { found ->
            val known = hlsOpts.map { normKey(it.url) }.toSet()
            extras = found.filter { !known.contains(normKey(it.url)) }
            rebuild()
            thread {
                for (o in extras) {
                    if (isHls(Video(o.url, ""))) continue
                    val vi = VInfo()
                    probe(Video(o.url, v.referer), vi)
                    o.size = vi.size
                }
                ui { rebuild() }
            }
        }
    }

    private val hSet = setOf(2160, 1440, 1080, 720, 576, 540, 480, 360, 240, 144)
    private val hRe1 = Regex("(?i)(?<![0-9])([0-9]{3,4})p(?![a-z0-9])")
    private val hRe2 = Regex("(?i)[/_\\-.](2160|1440|1080|720|480|360|240|144)(?=[/_\\-.?&]|$)")

    /** 720p / 1080p ... taken from a label or a url, 0 when there is no hint. */
    private fun heightOf(s: String): Int {
        for (m in hRe1.findAll(s)) {
            val h = m.groupValues[1].toInt()
            if (h in hSet) return h
        }
        return hRe2.find(s)?.groupValues?.get(1)?.toIntOrNull() ?: 0
    }

    /** Looks through the page (video tags + the page source) for other video files with a quality in their name. */
    private fun scanPage(v: Video, cb: (List<QOpt>) -> Unit) {
        if (YouTube.isYoutubePage(web.url)) return
        val js = """(function(){var out=[];
            document.querySelectorAll('video,source').forEach(function(e){
              var u=e.src||e.currentSrc;if(!u)return;
              var l=e.getAttribute('label')||e.getAttribute('res')||e.getAttribute('size')||e.getAttribute('title')||'';
              out.push(l+'|'+u)});
            var h=document.documentElement.outerHTML;if(h.length>3000000)h=h.slice(0,3000000);
            return JSON.stringify({u:out,h:h})})()"""
        web.evaluateJavascript(js) { res ->
            thread {
                val list = ArrayList<QOpt>()
                try {
                    val str = org.json.JSONTokener(res ?: "").nextValue() as? String ?: return@thread
                    val o = org.json.JSONObject(str)
                    val seen = HashSet<String>()
                    seen.add(normKey(v.url))
                    val base = web.url ?: v.referer
                    fun add(raw: String, hint: Int) {
                        if (list.size >= 12) return
                        var u = raw.replace("\\/", "/").replace("\\u0026", "&").replace("&amp;", "&")
                        if (u.startsWith("//")) u = "https:$u"
                        if (!u.startsWith("http")) u = try { resolve(base, u) } catch (e: Exception) { return }
                        if (isAdUrl(u) || isJunkSegment(u)) return
                        val h = if (hint > 0) hint else heightOf(u)
                        if (h <= 0) return
                        if (!seen.add(normKey(u))) return
                        list.add(QOpt(if (isHls(Video(u, ""))) "${h}p (stream)" else "${h}p", 1, u, h))
                    }
                    val arr = o.getJSONArray("u")
                    for (i in 0 until arr.length()) {
                        val e = arr.getString(i)
                        add(e.substringAfter("|"), heightOf(e.substringBefore("|")))
                    }
                    val html = o.getString("h").replace("\\/", "/").replace("\\u0026", "&")
                    val re = Regex("https?://[^\\s\"'<>\\\\)]+?\\.(?:mp4|m3u8)(?:\\?[^\\s\"'<>\\\\)]*)?")
                    for (m in re.findAll(html)) add(m.value, 0)
                } catch (e: Throwable) {
                }
                ui { cb(list) }
            }
        }
    }

    private fun onPick(v: Video) {
        if (!isHls(v)) {
            startDownload(v)
            return
        }
        thread {
            try {
                val text = fetchText(v.url, v.referer)
                val vars = if (text.contains("#EXT-X-STREAM-INF")) parseVariants(text, v.url) else emptyList()
                ui {
                    if (vars.size >= 2) showQuality(v, vars)
                    else startDownload(v, vars.firstOrNull()?.url, vars.firstOrNull()?.label)
                }
            } catch (e: Exception) {
                ui { startDownload(v) }
            }
        }
    }

    private fun showQuality(v: Video, vars: List<Variant>) {
        val dp = resources.displayMetrics.density
        val sp = Spinner(this)
        val labels = vars.mapIndexed { i, x -> if (i == 0) x.label + " - highest" else x.label }
        sp.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, labels)
        val box = LinearLayout(this).apply {
            setPadding((24 * dp).toInt(), (16 * dp).toInt(), (24 * dp).toInt(), 0)
            addView(sp, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        AlertDialog.Builder(this)
            .setTitle("Select quality")
            .setView(box)
            .setPositiveButton("Download") { _, _ ->
                val x = vars[sp.selectedItemPosition]
                startDownload(v, x.url, x.label)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    /** Waits for a free download slot (the queue). Throws DlCancelled when cancelled while waiting. */
    private fun waitSlot(dl: Dl) {
        var shown = false
        while (!Store.slots.tryAcquire(300, java.util.concurrent.TimeUnit.MILLISECONDS)) {
            if (dl.cancelled) throw DlCancelled()
            if (!shown) {
                shown = true
                dl.percent = -1
                dl.text = "Queued - waiting for a free slot"
                refreshStatus()
            }
        }
        if (dl.cancelled) {
            Store.slots.release()
            throw DlCancelled()
        }
        if (shown) dl.text = "Starting..."
    }

    private fun online(): Boolean = try {
        val cm = getSystemService(android.net.ConnectivityManager::class.java)
        val caps = cm.getNetworkCapabilities(cm.activeNetwork)
        caps != null && caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET)
    } catch (e: Exception) {
        true
    }

    /** Runs a download; when it fails (connection lost...) waits for the network and starts it again (3 times). */
    private fun <T> withRetry(dl: Dl, work: () -> T): T {
        var attempt = 0
        var lastProg = 0
        while (true) {
            try {
                return work()
            } catch (e: Exception) {
                // progress since the last failure means the network came and went: do not use up the retries
                val prog = dl.hlsDone + (dl.doneChunks?.count { it } ?: 0)
                if (prog > lastProg) { attempt = 0; lastProg = prog }
                attempt++
                if (attempt > 3 || dl.cancelled) throw e
                if (prog == 0) {
                    removePartial(dl)
                    dl.bytes = 0L
                }
                dl.percent = -1
                dl.pause(false)
                if (!online()) {
                    // no internet (data / Wi-Fi off): wait as long as it takes, it goes on by itself
                    attempt--
                    dl.text = "Waiting for internet..."
                    refreshStatus()
                    while (!online()) {
                        dl.checkpoint()
                        Thread.sleep(1000)
                    }
                    dl.text = "Resuming..."
                    refreshStatus()
                } else {
                    dl.text = "Connection problem - retrying ($attempt/3)"
                    refreshStatus()
                }
                for (i in 1..attempt * 2) {
                    dl.checkpoint()
                    Thread.sleep(1000)
                }
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    //  "Paste link" page: paste a link -> preview -> quality list -> Download (nothing else opens)
    // ---------------------------------------------------------------------------------------------

    private var lastClip = ""
    private var pasteOpen = false
    /** true only while the floating button starts its download: no "Already downloaded" question (it would hide behind the Downloads page) */
    private var autoForce = false
    private var pasteDlg: android.app.Dialog? = null

    /** When the app comes to the front and the clipboard holds a video link, offer to open it. */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || pasteOpen) return
        val l = clipLink().trimEnd(')', ']', '.', ',', '"', '\'')
        if (l.isEmpty() || l == lastClip) return
        // already downloaded with the floating button / Copy link: no "Link in the clipboard" question
        if (Pending.isHandled(applicationContext, l)) { lastClip = l; return }
        val host = (Uri.parse(l).host ?: "").lowercase()
        val known = listOf("youtube.com", "youtu.be", "tiktok.com", "facebook.com", "fb.watch", "instagram.com",
            "twitter.com", "x.com", "v.redd.it", "vimeo.com", "pinterest.com", "pin.it",
            "reddit.com", "redd.it", "threads.net", "snapchat.com", "tumblr.com", "linkedin.com").any { host == it || host.endsWith(".$it") }
        if (!known && !isDirectVideoUrl(l) && !isDirectImageUrl(l)) return
        lastClip = l
        darkConfirm("Link in the clipboard", l.take(90), "Open", "Not now", false) { openPaste(l) }
    }

    private fun clipLink(): String {
        val cm = getSystemService(android.content.ClipboardManager::class.java)
        val clip = cm?.primaryClip
        val text = if (clip != null && clip.itemCount > 0) clip.getItemAt(0).coerceToText(this).toString() else ""
        return Regex("https?://\\S+").find(text)?.value ?: ""
    }

    /** A link shared from another app (Share -> VideoSaver) opens the paste page with the link filled in. */
    /** The profile page asked to show a creator's page in the app browser. */
    private fun handleBrowse(i: Intent?) {
        if (i == null) return
        val u = i.getStringExtra("browse_url") ?: return
        i.removeExtra("browse_url")
        pasteDlg?.let { try { it.dismiss() } catch (e: Exception) { } }
        urlBox.setText(u)
        web.loadUrl(u)
        watchForVideo()
    }

    /** Several videos picked on a creator's page: each one is read and downloaded in the best quality, one after another. */
    private fun handleBatch(i: Intent?) {
        val urls = i?.getStringArrayListExtra("batch_urls") ?: return
        i.removeExtra("batch_urls")
        if (urls.isEmpty()) return
        thread {
            var n = 0
            for (u in urls) {
                val yi = try { YtDlp.info(applicationContext, u, Uri.parse(u).host ?: "") } catch (e: Exception) { null } ?: continue
                val f = yi.fmts.firstOrNull() ?: continue
                n++
                runOnUiThread { startYtDlpDownload(u, yi, f.selector, f.label, false, f, confirmDup = false) }
            }
            val failed = urls.size - n
            runOnUiThread { if (failed > 0) toast("$failed video(s) could not be read") }
        }
    }

    private fun handleShare(i: Intent?) {
        if (i == null || i.action != Intent.ACTION_SEND) return
        val text = i.getStringExtra(Intent.EXTRA_TEXT) ?: return
        val m = Regex("https?://\\S+").find(text) ?: return
        i.removeExtra(Intent.EXTRA_TEXT)
        if (i.getBooleanExtra("yt_audio", false)) {
            // Music page: the song is saved as MP3
            i.removeExtra("yt_audio")
            val u = m.value
            thread {
                val yi = try { YtDlp.info(applicationContext, u, "youtube.com") } catch (e: Exception) { null }
                runOnUiThread {
                    if (yi == null) toast("Could not read the song")
                    else {
                        startYtDlpDownload(u, yi, "ba/b", "MP3", true, confirmDup = false)
                        startActivity(Intent(this, DownloadsActivity::class.java))
                    }
                }
            }
            return
        }
        if (i.getBooleanExtra("auto_page", false)) {
            // floating button: the link goes into the "Paste link" page, is looked up and downloaded by itself
            i.removeExtra("auto_page")
            lastClip = m.value.trimEnd(')', ']', '.', ',', '"', '\'')   // so the "Link in the clipboard" question does not pop up on top
            openPaste(m.value, autoDl = true)
            return
        }
        if (i.getBooleanExtra("auto_best", false)) {
            i.removeExtra("auto_best")
            autoBest(m.value)
            return
        }
        openPaste(m.value)
    }

    /** Floating button: the copied link is downloaded right away in the highest quality, then the person goes back to the other app. */
    private fun autoBest(u: String) {
        moveTaskToBack(true)
        thread {
            val yi = try { YtDlp.info(applicationContext, u, Uri.parse(u).host ?: "") } catch (e: Exception) { null }
            val f = yi?.fmts?.firstOrNull()
            runOnUiThread {
                if (yi != null && f != null) startYtDlpDownload(u, yi, f.selector, f.label, false, f)
                else {
                    // not a plain video (photo post, unknown site...): show the normal download page instead
                    startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
                    openPaste(u)
                }
            }
        }
    }

    private fun isDirectVideoUrl(u: String): Boolean {
        val p = u.substringBefore("?").lowercase()
        return p.endsWith(".mp4") || p.endsWith(".m3u8") || p.endsWith(".webm") || p.endsWith(".mkv")
    }

    private fun isDirectImageUrl(u: String): Boolean {
        val p = u.substringBefore("?").lowercase()
        return listOf(".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif").any { p.endsWith(it) }
    }

    /** Works out what a pasted link holds. Runs on a background thread. Throws "NOVIDEO" when nothing was found. */
    private fun resolveLink(u: String): PResult {
        val host = (Uri.parse(u).host ?: "").lowercase()
        if (host.contains("youtube.com") || host.contains("youtu.be")) throw Exception("YOUTUBE_DISABLED")
        if (isDirectVideoUrl(u)) {
            return videoResult(Video(u, ""), "", "")
        }
        if (isDirectImageUrl(u)) {
            val name = Uri.parse(u).lastPathSegment?.substringBeforeLast('.')?.take(80).orEmpty().ifBlank { "Photo" }
            return slideResult(Slide(name, listOf(u), "", "", ""))
        }
        var quick: PageInfo? = null
        if (YtDlp.supports(host)) {
            // yt-dlp (Facebook / Instagram / TikTok) and the quick page reader run AT THE SAME TIME. A photo post is shown
            // as soon as the quick reader finds it, so we no longer wait for yt-dlp to fail with "Unsupported URL".
            val ytRef = AtomicReference<YtDlp.Info?>(null)
            val ytDone = java.util.concurrent.atomic.AtomicBoolean(false)
            val qRef = AtomicReference<PageInfo?>(null)
            val qDone = java.util.concurrent.atomic.AtomicBoolean(false)
            thread { try { ytRef.set(YtDlp.info(applicationContext, u, host)) } catch (e: Throwable) { }; ytDone.set(true) }
            thread { try { qRef.set(inspect(u)) } catch (e: Throwable) { }; qDone.set(true) }
            while (!ytDone.get()) {
                val q = qRef.get()
                val qs = q?.slide
                if (qDone.get() && qs != null) return slideResult(qs)
                Thread.sleep(40)
            }
            val yi = ytRef.get()
            if (yi != null) return ytdlpResult(u, yi)
            while (!qDone.get()) Thread.sleep(40)
            quick = qRef.get()
        } else {
            // any other website (a page found with Google, Twitter/X, Reddit, Vimeo...): yt-dlp first, then the older methods
            val yi = try { YtDlp.info(applicationContext, u, host, true, 40) } catch (e: Throwable) { null }
            if (yi != null) return ytdlpResult(u, yi)
        }
        val social = host.contains("instagram.com") || host.contains("facebook.com") || host.contains("fb.watch") ||
            host.contains("fb.com") || host.contains("threads.net")
        var found: PageInfo? = if (social) cobalt(u) else null
        if (found == null) found = quick
        if (found == null) found = inspect(u)
        if (found == null && !social) found = cobalt(u)
        val page: PageInfo = found ?: throw Exception("NOVIDEO")
        val s = page.slide
        if (s != null) return slideResult(s)
        return videoResult(Video(page.video!!, u), page.title, page.image)
    }

    private fun ytdlpResult(u: String, yi: YtDlp.Info): PResult {
        val items = yi.fmts.mapIndexed { i, f ->
            var l = f.label
            if (f.size > 0) l += String.format("  •  %.1f MB", f.size / 1048576.0)
            if (i == 0 && yi.fmts.size > 1) l += "  •  Highest"
            PItem(l) { startYtDlpDownload(u, yi, f.selector, f.label, false, f) }
        }
        val groups = arrayListOf(PGroup("Video", items))
        val audioItems = arrayListOf(
            PItem("MP3  •  works everywhere") { startYtDlpDownload(u, yi, "ba/b", "MP3", true) },
            PItem("Audio (M4A)  •  sound only") { startYtDlpDownload(u, yi, "ba/b", "Audio (M4A)", true) })
        if ((Uri.parse(u).host ?: "").contains("tiktok") || yi.track.isNotBlank())
            audioItems.add(0, PItem("Find the full song  •  MP3 / video") { findFullSong(u, yi) })
        groups.add(PGroup("Audio only", audioItems))
        val pills = arrayListOf(yi.site)
        if (YtDlp.supports(Uri.parse(u).host ?: "")) pills.add("No watermark")
        if (yi.duration > 0) pills.add(fmtDur(yi.duration))
        val h = yi.handle
        return PResult(yi.title.take(120), yi.thumb, pills, groups, null, yi.profileUrl, h, yi.uploader)
    }

    /** The song a TikTok video uses: its name is looked up, the full song is found on YouTube and saved as MP3. */
    private fun findFullSong(u: String, yi: YtDlp.Info) {
        thread {
            val song = try {
                if ((Uri.parse(u).host ?: "").contains("tiktok")) SongFinder.find(u) ?: SongFinder.fromName(yi.track, yi.artist).takeIf { yi.track.isNotBlank() }
                else SongFinder.fromName(yi.track, yi.artist)
            } catch (e: Exception) { SongFinder.why = "Could not find the song. Check the internet."; null }
            runOnUiThread {
                if (song == null) { toast(SongFinder.why); return@runOnUiThread }
                val opts = arrayOf("Full song  \u2022  MP3", "Full music video  \u2022  MP4 (best quality)")
                android.app.AlertDialog.Builder(this)
                    // a message would hide the list, so the song and singer go in the title
                    .setTitle("Found: " + song.name + (if (song.artist.isNotEmpty()) " \u2022 " + song.artist else ""))
                    .setItems(opts) { _, which ->
                        thread {
                            val yi = try { YtDlp.info(applicationContext, song.ytUrl, "youtube.com") } catch (e: Exception) { null }
                            runOnUiThread {
                                val f = yi?.fmts?.firstOrNull()
                                when {
                                    yi == null -> toast("Could not read the song")
                                    which == 0 -> startYtDlpDownload(song.ytUrl, yi, "ba/b", "MP3", true)
                                    f != null -> startYtDlpDownload(song.ytUrl, yi, f.selector, f.label, false, f)
                                    else -> toast("Could not read the video")
                                }
                            }
                        }
                    }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
        }
    }

    /** Downloads a Facebook / Instagram / TikTok post with yt-dlp. A network error continues from the part already saved. */
    private fun startYtDlpDownload(u: String, yi: YtDlp.Info, selector: String, label: String, audio: Boolean, fmt: YtDlp.Fmt? = null, confirmDup: Boolean = true) {
        if (confirmDup && !autoForce && DlHistory.has(applicationContext, u)) {
            android.app.AlertDialog.Builder(this)
                .setTitle("Already downloaded")
                .setMessage("You already downloaded this video before. Download it again?")
                .setPositiveButton("Download again") { _, _ -> startYtDlpDownload(u, yi, selector, label, audio, fmt, confirmDup = false) }
                .setNegativeButton("Cancel", null)
                .show()
            return
        }
        val dk = "ytdlp|" + normKey(u) + "|" + label
        if (!activeKeys.add(dk)) {
            toast("This video is already downloading")
            return
        }
        val dl = Dl(yi.title.take(80))
        dl.thumb = yi.thumb
        dl.sub = yi.site + " " + label
        dl.folder = if (audio) "Audio" else siteFolder(u)
        dl.retry = { startYtDlpDownload(u, yi, selector, label, audio, fmt, confirmDup = false) }
        downloads.add(dl)
        refreshStatus()
        if (active.getAndIncrement() == 0) {
            startForegroundService(Intent(this, KeepAliveService::class.java))
        }
        val base = "vsdl_" + Integer.toHexString((u + "|" + selector).hashCode())
        Pending.add(applicationContext, u, selector, label, audio)
        Pending.markHandled(applicationContext, u)
        DlHistory.add(applicationContext, u)
        thread {
            var gotSlot = false
            try {
                waitSlot(dl)
                gotSlot = true
                // fast way: one plain MP4 is fetched in many parts at once (same file, same quality). If the
                // server refuses, the normal yt-dlp download below runs instead.
                var fast = false
                if (!audio && fmt != null && fmt.direct.isNotEmpty()) {
                    dl.fileName = safeFileName(yi.title)
                    val vid = Video(fmt.direct, fmt.referer)
                    try {
                        downloadDirect(vid, dl)
                        fast = true
                    } catch (e: DlCancelled) {
                        throw e
                    } catch (e: Throwable) {
                        if (dl.cancelled) throw DlCancelled()
                        if (dl.doneChunks?.any { it } == true) {
                            // the network dropped half way: continue the same file
                            withRetry(dl) {
                                downloadDirect(vid, dl)
                                if (dl.cancelled) throw DlCancelled()
                            }
                            fast = true
                        } else {
                            removePartial(dl)
                            dl.doneChunks = null
                            dl.bytes = 0L
                            dl.percent = -1
                            dl.speed = ""
                        }
                    }
                }
                if (!fast) {
                var result: File? = null
                withRetry(dl) {
                    try {
                        result = YtDlp.download(applicationContext, u, selector, audio, base,
                            { dl.cancelled }, { while (dl.paused && !dl.cancelled) Thread.sleep(200) },
                            { pct, sp ->
                                dl.speed = sp
                                dl.percent = pct
                                progress(dl, "$pct%")
                            }, audioFmt = if (label == "MP3") "mp3" else "m4a")
                    } catch (e: Exception) {
                        // cancelling stops the yt-dlp process, which shows up here as an error
                        if (dl.cancelled) throw DlCancelled()
                        throw e
                    }
                    if (dl.cancelled) throw DlCancelled()
                }
                var f = result ?: throw Exception("Download failed")
                if (!audio && !YtDlp.hasPlayableVideo(f)) {
                    // sound without a picture: download again as H.264, and as a last try convert it
                    for (attempt in 1..2) {
                        YtDlp.cleanup(applicationContext, base)
                        dl.percent = 0
                        progress(dl, "Fixing the video")
                        val f2 = try {
                            YtDlp.download(applicationContext, u, if (attempt == 1) YtDlp.safeSelector(label) else selector, false, base,
                                { dl.cancelled }, { while (dl.paused && !dl.cancelled) Thread.sleep(200) },
                                { pct, sp -> dl.speed = sp; dl.percent = pct; progress(dl, "$pct%") },
                                recode = attempt == 2)
                        } catch (e: Exception) {
                            if (dl.cancelled) throw DlCancelled()
                            null
                        }
                        if (f2 != null) f = f2
                        if (f2 != null && YtDlp.hasPlayableVideo(f2)) break
                    }
                }
                dl.percent = 99
                progress(dl, "Saving")
                val ext = f.extension.lowercase().ifEmpty { if (audio) "m4a" else "mp4" }
                val mime = if (audio) (if (ext == "mp3") "audio/mpeg" else "audio/mp4") else if (ext == "webm") "video/webm" else "video/mp4"
                val safe = safeFileName(yi.title)
                f.inputStream().use { inp -> createOut(ext, mime, safe, dl).use { out -> inp.copyTo(out, 1048576) } }
                }
                dl.percent = 100
                dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
                dl.state = 1
                notifyDone("Download complete: ${yi.title.take(50)}", dl)
                Pending.remove(applicationContext, u, selector)
            } catch (e: DlCancelled) {
                Pending.remove(applicationContext, u, selector)
                removePartial(dl)
                Store.downloads.remove(dl)
            } catch (e: Throwable) {
                val m = Err.text(applicationContext, e)
                removePartial(dl)
                dl.text = "Failed. $m"
                dl.state = 2
                notifyDone("Download failed. $m")
                Pending.remove(applicationContext, u, selector)
                ui { toast(m) }
            } finally {
                if (dl.state != 0 || dl.cancelled) YtDlp.cleanup(applicationContext, base)
                if (gotSlot) Store.slots.release()
                activeKeys.remove(dk)
                refreshStatus()
                if (active.decrementAndGet() == 0) {
                    stopService(Intent(applicationContext, KeepAliveService::class.java))
                }
            }
        }
    }

    private fun videoResult(v: Video, title: String, thumb: String): PResult {
        val t = title.ifBlank { Uri.parse(v.url).lastPathSegment ?: "video" }.take(120)
        val info = VInfo()
        val items = ArrayList<PItem>()
        if (isHls(v)) {
            val vars = try {
                val txt = fetchText(v.url, v.referer)
                plText[v.url] = txt
                if (txt.contains("#EXT-X-STREAM-INF")) parseVariants(txt, v.url) else emptyList()
            } catch (e: Exception) {
                emptyList()
            }
            probe(v, info)
            if (vars.isEmpty()) items.add(PItem("Original quality") { startDownload(v, null, null, t) })
            else vars.forEachIndexed { i, x ->
                items.add(PItem(if (i == 0) x.label + "  •  Highest" else x.label) { startDownload(v, x.url, x.label, t) })
            }
        } else {
            probe(v, info)
            val h = heightOf(v.url)
            var l = if (h > 0) "${h}p" else "Original quality"
            if (info.size > 0) l += String.format("  •  %.1f MB", info.size / 1048576.0)
            items.add(PItem(l) { startDownload(v, null, null, t) })
        }
        val groups = arrayListOf(PGroup("Video", items))
        groups.add(PGroup("Audio only", listOf(PItem("Audio (M4A)  •  sound only") { startAudioDownload(v, t) })))
        val pills = ArrayList<String>()
        pills.add(if (isHls(v)) "M3U8" else "MP4")
        if (info.size > 0) pills.add(String.format("%.1f MB", info.size / 1048576.0))
        if (info.dur > 0) pills.add(fmtDur(info.dur))
        return PResult(t, thumb, pills, groups, v)
    }

    private fun slideResult(s: Slide): PResult {
        val n = s.images.size
        val hasMusic = s.music.isNotEmpty()
        if (s.bytes < 0) s.bytes = photoBytes(s)
        val sz = if (s.bytes > 0) String.format("  •  %.1f MB", s.bytes / 1048576.0) else ""
        val items = ArrayList<PItem>()
        if (!hasMusic) items.add(PItem((if (n == 1) "Photo (JPG)" else "Photos  •  $n images") + sz) { startSlideDownload(s, 1) })
        if (hasMusic || n > 1) items.add(PItem("Slideshow video (MP4)  •  $n photos" + (if (hasMusic) " + music" else "")) { startSlideDownload(s, 0) })
        if (hasMusic) items.add(PItem("Photos only  •  $n images" + sz) { startSlideDownload(s, 1) })
        if (hasMusic) items.add(PItem("Music only" + (if (s.musicTitle.isNotBlank()) "  •  " + s.musicTitle.take(40) else "")) { startSlideDownload(s, 2) })
        val pills = arrayListOf("Photo post", if (n == 1) "1 photo" else "$n photos")
        if (s.bytes > 0) pills.add(String.format("%.1f MB", s.bytes / 1048576.0))
        if (hasMusic) pills.add("Music")
        val sh = s.handle.ifEmpty { YtDlp.tiktokHandle(s.referer) }
        return PResult(s.title, s.images[0], pills, listOf(PGroup("", items)), null,
            if (sh.isNotEmpty()) "https://www.tiktok.com/@$sh" else "", sh, s.creator)
    }

    /** Full size of all photos: every picture is asked at the same time (about a second), -1 when a server does not tell. */
    private fun photoBytes(s: Slide): Long {
        if (s.images.isEmpty() || s.images.size > 30) return -1L
        val pool = java.util.concurrent.Executors.newFixedThreadPool(minOf(8, s.images.size))
        return try {
            val futs = pool.invokeAll(s.images.map { img ->
                java.util.concurrent.Callable<Long> {
                    var len = -1L
                    try {
                        val c = open(img, s.referer, 4000)
                        c.requestMethod = "HEAD"
                        if (c.responseCode in 200..299) len = c.contentLengthLong
                        c.disconnect()
                    } catch (e: Exception) { }
                    if (len <= 0) len = probeRange(Video(img, s.referer))
                    len
                }
            }, 3, java.util.concurrent.TimeUnit.SECONDS)
            var sum = 0L
            for (f in futs) {
                val v = try { if (f.isCancelled) -1L else f.get() } catch (e: Exception) { -1L }
                if (v <= 0) return -1L
                sum += v
            }
            sum
        } catch (e: Exception) {
            -1L
        } finally {
            pool.shutdownNow()
        }
    }

    private fun openPaste(initial: String = "", autoDl: Boolean = false) {
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        val cBg = Color.parseColor("#000000")
        val cCard = Color.parseColor("#1C1C1E")
        val cSel = Color.parseColor("#12301F")
        val cAccent = Color.parseColor("#34C759")
        val cSub = Color.parseColor("#8E8E93")
        pasteDlg?.let { try { it.dismiss() } catch (e: Exception) { } }
        val d = android.app.Dialog(this, android.R.style.Theme_Material_NoActionBar)
        pasteDlg = d
        val mw = LinearLayout.LayoutParams.MATCH_PARENT
        val wc = LinearLayout.LayoutParams.WRAP_CONTENT

        val backBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_back)
            setColorFilter(Color.parseColor("#FFFFFF"))
            contentDescription = "Back"
            scaleType = ImageView.ScaleType.CENTER
            background = rounded(Color.parseColor("#2C2C2E"), 14f)
            setOnClickListener { d.dismiss() }
        }
        val barTitle = TextView(this).apply {
            text = "Paste link"
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER_VERTICAL
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(backBtn, LinearLayout.LayoutParams(px(40), px(40)).apply { setMargins(px(4), 0, px(10), 0) })
            addView(barTitle, LinearLayout.LayoutParams(0, px(42), 1f))
        }

        val input = EditText(this).apply {
            hint = "Paste one link, or many links at once"
            setHintTextColor(Color.parseColor("#636366"))
            setTextColor(Color.WHITE)
            textSize = 15f
            setSingleLine(true)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setPadding(px(14), px(0), px(14), px(0))
            background = rounded(cCard, 16f)
        }
        val pasteB = TextView(this).apply {
            text = "Paste"
            textSize = 14f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            background = rounded(cAccent, 16f)
        }
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(px(16), px(6), px(16), px(6))
            addView(input, LinearLayout.LayoutParams(0, px(38), 1f).apply { rightMargin = px(8) })
            addView(pasteB, LinearLayout.LayoutParams(px(61), px(38)))
        }
        val spin = SkeletonView(this)
        val loadTv = TextView(this).apply {
            text = "Looking for the video..."
            textSize = 14f
            setTextColor(cSub)
            gravity = Gravity.CENTER
            setPadding(0, px(14), 0, 0)
        }
        // the loading page: the result layout as a shimmering skeleton
        val loadBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            addView(spin, LinearLayout.LayoutParams(mw, wc))
        }
        val statusTv = TextView(this).apply {
            textSize = 13f
            setTextColor(cSub)
            setPadding(px(20), px(10), px(20), px(4))
            visibility = View.GONE
        }
        val openWeb = TextView(this).apply {
            text = "Open this link in the browser instead"
            textSize = 14f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            background = rounded(cCard, 16f)
            visibility = View.GONE
        }
        val serverBtn = TextView(this).apply {
            textSize = 13f
            gravity = Gravity.CENTER
            setTextColor(cSub)
            setPadding(px(16), px(8), px(16), px(8))
        }
        val resultBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(16), px(4), px(16), px(16))
        }
        val scroll = ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            addView(resultBox)
        }
        val dlb = TextView(this).apply {
            text = "Download"
            textSize = 15f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER
            background = rounded(cAccent, 18f)
            visibility = View.GONE
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            addView(bar, LinearLayout.LayoutParams(mw, wc))
            addView(row, LinearLayout.LayoutParams(mw, wc))
            addView(statusTv, LinearLayout.LayoutParams(mw, wc))
            addView(loadBox, LinearLayout.LayoutParams(mw, wc))
            addView(openWeb, LinearLayout.LayoutParams(mw, px(37)).apply { setMargins(px(16), px(6), px(16), px(6)) })
            addView(serverBtn, LinearLayout.LayoutParams(mw, wc))
            addView(scroll, LinearLayout.LayoutParams(mw, 0, 1f))
            addView(dlb, LinearLayout.LayoutParams(mw, px(45)).apply { setMargins(px(16), px(8), px(16), px(16)) })
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            view.setPadding(b.left, b.top, b.right, b.bottom)
            insets
        }

        var gen = 0
        var lastUrl = ""
        var autoNext = autoDl   // floating button: press Download by itself once the link is read
        var player: PreviewPlayer? = null
        var groups: List<PGroup> = emptyList()
        var gi = 0
        var sel = 0
        val qBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val tabs = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        lateinit var drawList: () -> Unit
        fun drawTabs() {
            tabs.removeAllViews()
            if (groups.size < 2) return
            groups.forEachIndexed { i, g ->
                tabs.addView(TextView(this).apply {
                    text = g.name
                    textSize = 14f
                    gravity = Gravity.CENTER
                    setTextColor(Color.WHITE)
                    setTypeface(typeface, android.graphics.Typeface.BOLD)
                    background = rounded(if (i == gi) cAccent else cCard, 16f)
                    setOnClickListener { gi = i; sel = 0; drawTabs(); drawList() }
                }, LinearLayout.LayoutParams(0, px(34), 1f).apply { rightMargin = px(8) })
            }
        }
        drawList = {
            qBox.removeAllViews()
            val items = groups.getOrNull(gi)?.items ?: emptyList()
            items.forEachIndexed { i, it ->
                val on = i == sel
                qBox.addView(TextView(this).apply {
                    text = it.label
                    textSize = 15f
                    setTextColor(if (on) Color.WHITE else Color.parseColor("#E5E5EA"))
                    setPadding(px(16), px(14), px(16), px(14))
                    background = if (on) rounded(cSel, 16f, cAccent, 1.5f) else rounded(cCard, 16f)
                    setOnClickListener { sel = i; drawList() }
                }, LinearLayout.LayoutParams(mw, wc).apply { bottomMargin = px(8) })
            }
        }

        fun show(r: PResult) {
            player?.release()
            player = null
            resultBox.removeAllViews()
            groups = r.groups.filter { it.items.isNotEmpty() }
            gi = 0
            sel = 0
            val img = ImageView(this).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = rounded(Color.parseColor("#2C2C2E"), 20f)
                outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
                clipToOutline = true
            }
            val box = FrameLayout(this)
            box.addView(img, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
            // floating button (autoDl): no preview player, so the video does not play (with sound) while it downloads
            val pv = if (autoDl) null else r.preview
            if (pv != null) {
                val hdr = HashMap<String, String>()
                hdr["User-Agent"] = ua
                hdr["Referer"] = if (pv.referer.isNotEmpty()) pv.referer else "https://" + (Uri.parse(pv.url).host ?: "") + "/"
                CookieManager.getInstance().getCookie(pv.url)?.let { hdr["Cookie"] = it }
                val pp = PreviewPlayer(this@MainActivity, pv.url, hdr, img) { }
                pp.hideFullscreenButton()
                box.addView(pp, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
                player = pp
            }
            resultBox.addView(box, LinearLayout.LayoutParams(mw, px(168)))
            resultBox.addView(TextView(this).apply {
                text = r.title
                textSize = 16f
                setTextColor(Color.WHITE)
                setTypeface(typeface, android.graphics.Typeface.BOLD)
                setPadding(px(2), px(16), px(2), px(8))
            })
            val pills = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            for (t in r.pills) {
                pills.addView(TextView(this).apply {
                    text = t
                    textSize = 12f
                    setTextColor(Color.WHITE)
                    setPadding(px(12), px(5), px(12), px(5))
                    background = rounded(cCard, 26f)
                }, LinearLayout.LayoutParams(wc, wc).apply { rightMargin = px(8) })
            }
            resultBox.addView(pills)
            if (r.profile.isNotEmpty()) {
                // creator card: round avatar + name, and a button on the right side that opens all their videos
                val isTt = r.profile.contains("tiktok.com")
                val isIg = r.profile.contains("instagram.com")
                val hasGrid = isTt || isIg   // TikTok and Instagram: grid of their videos. Facebook: opens the page in the browser.
                val who = r.creator.ifBlank { if (r.handle.isNotEmpty()) "@" + r.handle else "Profile" }
                val av = TikTokAvatar.view(this, who, if (isTt) r.handle else if (isIg) "ig:" + r.handle else "", px(42), 17f)
                val names = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(TextView(this@MainActivity).apply {
                        text = who
                        textSize = 15f
                        setTextColor(Color.WHITE)
                        setTypeface(typeface, android.graphics.Typeface.BOLD)
                        maxLines = 1
                        ellipsize = android.text.TextUtils.TruncateAt.END
                    })
                    addView(TextView(this@MainActivity).apply {
                        text = if (r.handle.isNotEmpty()) "@" + r.handle else if (isTt) "TikTok creator" else if (isIg) "Instagram" else "Facebook"
                        textSize = 12f
                        setTextColor(cSub)
                        maxLines = 1
                    })
                }
                val go = TextView(this).apply {
                    text = if (hasGrid) "Videos  \u203A" else "Open  \u203A"
                    textSize = 13.5f
                    gravity = Gravity.CENTER
                    setTextColor(Color.WHITE)
                    setTypeface(typeface, android.graphics.Typeface.BOLD)
                    setPadding(px(16), 0, px(16), 0)
                    background = rounded(cAccent, 22f)
                }
                val card = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(12), px(10), px(12), px(10))
                    background = rounded(cCard, 18f)
                    isClickable = true
                    addView(av, LinearLayout.LayoutParams(px(42), px(42)).apply { rightMargin = px(12) })
                    addView(names, LinearLayout.LayoutParams(0, wc, 1f))
                    addView(go, LinearLayout.LayoutParams(wc, px(36)).apply { leftMargin = px(8) })
                    setOnClickListener {
                        if (hasGrid) {
                            startActivity(Intent(this@MainActivity, ProfileActivity::class.java)
                                .putExtra("url", r.profile).putExtra("handle", r.handle).putExtra("name", r.creator))
                        } else {
                            // Facebook: open the page in the app browser (tap a video there and the app picks it up)
                            d.dismiss()
                            urlBox.setText(r.profile)
                            web.loadUrl(r.profile)
                            watchForVideo()
                        }
                    }
                }
                resultBox.addView(card, LinearLayout.LayoutParams(mw, wc).apply { topMargin = px(14) })
                // read the creator's first videos now, so the profile page opens at once
                if (isTt && r.handle.isNotEmpty()) ProfileFeed.prefetch(applicationContext, r.profile, r.handle)   // not for Instagram: it limits how often a list may be read
            }
            resultBox.addView(TextView(this).apply {
                text = "SELECT QUALITY"
                textSize = 12f
                setTextColor(cSub)
                letterSpacing = 0.1f
                setPadding(px(2), px(22), px(2), px(8))
            })
            resultBox.addView(tabs, LinearLayout.LayoutParams(mw, wc).apply { bottomMargin = px(10) })
            resultBox.addView(qBox)
            drawTabs()
            drawList()
            dlb.visibility = View.VISIBLE
            // picture first (so the box is never empty): the post's own image, else a frame taken from the video
            thread {
                var bmp: Bitmap? = if (r.thumb.isNotEmpty()) YouTube.fetchBitmap(r.thumb) else null
                if (bmp == null && pv != null) {
                    bmp = try { makeThumb(pv, VInfo()) } catch (e: Throwable) { null }
                }
                val b = bmp
                if (b != null) ui { img.setImageBitmap(b) }
            }
        }

        /** Several links pasted together: every one is added to the queue in its best quality. */
        fun bulk(urls: List<String>) {
            val my = ++gen
            player?.release()
            player = null
            resultBox.removeAllViews()
            dlb.visibility = View.GONE
            openWeb.visibility = View.GONE
            statusTv.text = "Adding ${urls.size} links..."
            statusTv.visibility = View.VISIBLE
            try {
                getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                    .hideSoftInputFromWindow(input.windowToken, 0)
            } catch (e: Exception) { }
            thread {
                var ok = 0
                var bad = 0
                for (u in urls) {
                    if (my != gen) return@thread
                    try {
                        val r = resolveLink(u)
                        val item = r.groups.firstOrNull { it.items.isNotEmpty() }?.items?.firstOrNull()
                        if (item == null) bad++
                        else {
                            ok++
                            ui { item.run() }
                        }
                    } catch (e: Throwable) {
                        bad++
                    }
                    val line = "Added $ok of ${urls.size}" + (if (bad > 0) "  ($bad failed)" else "")
                    ui { if (my == gen) statusTv.text = line }
                }
                ui {
                    if (my == gen) statusTv.text = "Done: $ok in the queue" + (if (bad > 0) ", $bad could not be read" else "") +
                        ". See the Downloads page."
                }
            }
        }

        fun load(raw: String) {
            val all = Regex("https?://\\S+").findAll(raw)
                .map { it.value.trimEnd(')', ']', '.', ',', '"', '\'') }.distinct().toList()
            if (all.size > 1) {
                lastUrl = all.joinToString(" ")
                bulk(all)
                return
            }
            val m = Regex("https?://\\S+").find(raw)
            if (m == null) {
                loadBox.visibility = View.GONE
                statusTv.text = "That is not a link. Paste a video link (it starts with http)."
                statusTv.visibility = View.VISIBLE
                return
            }
            val u = m.value.trimEnd(')', ']', '.', ',', '"', '\'')
            lastUrl = u
            lastClip = u
            val my = ++gen
            player?.release()
            player = null
            resultBox.removeAllViews()
            dlb.visibility = View.GONE
            openWeb.visibility = View.GONE
            statusTv.visibility = View.GONE
            loadBox.visibility = View.VISIBLE
            try {
                getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                    .hideSoftInputFromWindow(input.windowToken, 0)
            } catch (e: Exception) { }
            thread {
                var res: PResult? = null
                var err: Throwable? = null
                try {
                    res = resolveLink(u)
                } catch (e: Throwable) {
                    err = e
                }
                val got = res
                val failed = err
                ui {
                    if (my == gen) {
                        loadBox.visibility = View.GONE
                        if (got != null) {
                            statusTv.visibility = View.GONE
                            val h2 = (Uri.parse(u).host ?: "").lowercase()
                            show(got)
                            if (autoNext) {
                                autoNext = false
                                // floating button: start the best quality download right now, then show the Downloads page
                                val item = groups.firstOrNull()?.items?.firstOrNull()
                                if (item != null) {
                                    autoForce = true
                                    try { d.dismiss(); item.run() }
                                    catch (e: Throwable) { toast("Could not start the download") }
                                    finally { autoForce = false }
                                    startActivity(Intent(this@MainActivity, DownloadsActivity::class.java))
                                }
                            }
                        } else {
                            val msg = failed?.message ?: failed?.javaClass?.simpleName ?: "error"
                            val h = (Uri.parse(u).host ?: "").lowercase()
                            val needsLogin = h.contains("instagram.com") || h.contains("facebook.com") || h.contains("fb.watch")
                            statusTv.text = if (msg == "YOUTUBE_DISABLED")
                                "YouTube downloads are not available in this app."
                            else if (msg == "NOVIDEO" && needsLogin)
                                "Could not read this post directly. Tap the button below to open it in the browser, press play on the video, then tap Found video. (Logging in once also works.)"
                            else if (msg == "NOVIDEO")
                                "No video found in this link. It may need a login, or the post has no video."
                            else Err.text(applicationContext, failed)
                            val yd = if (msg != "YOUTUBE_DISABLED" && YtDlp.supports(h)) YtDlp.lastError else ""
                            if (yd.contains("login required", true) || yd.contains("rate-limit", true) || yd.contains("cookies", true)) {
                                // yt-dlp needs the person to be logged in: say how, in plain words
                                val site = if (h.contains("instagram")) "Instagram" else if (h.contains("tiktok")) "TikTok" else "Facebook"
                                statusTv.text = "$site gives this video only to a logged-in account.\n\n" +
                                    "1. Tap the button below (it opens the link in the app browser)\n" +
                                    "2. Log in to $site there, one time only\n" +
                                    "3. Come back here and paste the link again"
                            } else if (yd.isNotEmpty()) statusTv.text = statusTv.text.toString() + "\n\n(yt-dlp: $yd)"
                            statusTv.visibility = View.VISIBLE
                            if (!(Uri.parse(u).host ?: "").lowercase().contains("youtu")) openWeb.visibility = View.VISIBLE
                        }
                    }
                }
            }
        }

        fun refreshServerBtn() {
            serverBtn.text = if (cobaltUrl().isNotEmpty()) "Download server is ON (no login needed)  •  tap to change"
            else "Instagram / Facebook without login: set up a server"
        }
        refreshServerBtn()
        serverBtn.setOnClickListener { askServer { refreshServerBtn() } }
        serverBtn.visibility = View.GONE   // the "set up a server" line is no longer shown

        openWeb.setOnClickListener {
            val u = lastUrl
            d.dismiss()
            if (u.isNotEmpty()) {
                urlBox.setText(u)
                web.loadUrl(u)
                watchForVideo()
            }
        }
        pasteB.setOnClickListener {
            val l = clipLink()
            if (l.isEmpty()) toast("No link in the clipboard. Copy a link first.")
            else {
                input.setText(l)
                load(l)
            }
        }
        input.setOnEditorActionListener { _, a, _ ->
            if (a == EditorInfo.IME_ACTION_GO || a == EditorInfo.IME_ACTION_DONE) {
                load(input.text.toString())
                true
            } else false
        }
        // a link pasted straight into the box (long press -> Paste) starts by itself
        val auto = Runnable {
            val all = Regex("https?://\\S+").findAll(input.text.toString())
                .map { it.value.trimEnd(')', ']', '.', ',', '"', '\'') }.distinct().toList()
            if (all.isNotEmpty() && all.joinToString(" ") != lastUrl) load(input.text.toString())
        }
        input.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
            override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: android.text.Editable?) {
                input.removeCallbacks(auto)
                input.postDelayed(auto, 700)
            }
        })
        dlb.setOnClickListener {
            val item = groups.getOrNull(gi)?.items?.getOrNull(sel)
            if (item != null) {
                d.dismiss()
                item.run()
                // the download page opens so the person sees it running
                startActivity(Intent(this@MainActivity, DownloadsActivity::class.java))
            }
        }
        d.setOnDismissListener {
            pasteOpen = false
            gen++
            input.removeCallbacks(auto)
            player?.release()
            player = null
        }
        d.setContentView(root)
        pasteOpen = true
        d.show()
        if (initial.isNotEmpty()) {
            input.setText(initial)
            load(initial)
        } else {
            // the clipboard can only be read once the window has focus
            root.postDelayed({
                val l = clipLink()
                if (l.isNotEmpty() && input.text.isEmpty()) {
                    input.setText(l)
                    load(l)
                } else {
                    input.requestFocus()
                }
            }, 300)
        }
    }

    /** Looks at a page address (TikTok photo post / any page with a video) and tells what it holds. */
    private fun fetchHtml(page: String, agent: String? = null): String? {
        val c = open(page, "")
        c.setRequestProperty("Accept-Language", "en-US,en;q=0.9")
        if (agent != null) c.setRequestProperty("User-Agent", agent)
        try {
            if (c.responseCode !in 200..299) return null
            saveCookies(c)
            return c.inputStream.bufferedReader().use { r ->
                val b = CharArray(1 shl 16)
                val sb = StringBuilder()
                while (sb.length < 6_000_000) {
                    val n = r.read(b)
                    if (n < 0) break
                    sb.append(b, 0, n)
                }
                sb.toString()
            }
        } finally {
            c.disconnect()
        }
    }

    /** TikTok and others only serve the video file to someone who holds the cookies the page gave out. */
    private fun saveCookies(c: HttpURLConnection) {
        try {
            val cm = CookieManager.getInstance()
            for ((k, v) in c.headerFields) {
                if (k != null && k.equals("Set-Cookie", ignoreCase = true)) {
                    v.forEach { cm.setCookie(c.url.toString(), it) }
                }
            }
            cm.flush()
        } catch (e: Exception) {
        }
    }

    /** TikTok through tikwm: gives the video WITHOUT the watermark, or the photos + music of a photo post. */
    private fun tikwm(page: String): PageInfo? {
        try {
            val txt = fetchText("https://www.tikwm.com/api/?hd=1&url=" + java.net.URLEncoder.encode(page, "UTF-8"), "")
            val j = org.json.JSONObject(txt)
            if (j.optInt("code", -1) != 0) return null
            val d = j.optJSONObject("data") ?: return null
            fun abs(u: String) = if (u.startsWith("/")) "https://www.tikwm.com$u" else u
            val title = d.optString("title").ifBlank { "TikTok" }
            val cover = abs(d.optString("cover"))
            val arr = d.optJSONArray("images")
            if (arr != null && arr.length() > 0) {
                val imgs = ArrayList<String>()
                for (i in 0 until arr.length()) {
                    val u = arr.optString(i)
                    if (u.startsWith("http")) imgs.add(u)
                }
                if (imgs.isNotEmpty()) {
                    val info = d.optJSONObject("music_info")
                    val mu = d.optString("music").ifBlank { info?.optString("play") ?: "" }
                    val mt = info?.optString("title") ?: ""
                    return PageInfo(title, imgs[0], null,
                        Slide(title.take(100), imgs, if (mu.startsWith("http")) abs(mu) else "", mt, page))
                }
            }
            val v = d.optString("hdplay").ifBlank { d.optString("play") }
            if (v.isBlank()) return null
            return PageInfo(title, cover, abs(v), null)
        } catch (e: Exception) {
            return null
        }
    }

    private fun cobaltUrl(): String =
        getSharedPreferences("vidro", MODE_PRIVATE).getString("cobalt_url", "")?.trim().orEmpty().trimEnd('/')

    /** Asks the person for the address (and key) of their own cobalt download server. */
    private fun askServer(done: () -> Unit) {
        val pad = (16 * resources.displayMetrics.density).toInt()
        val prefs = getSharedPreferences("vidro", MODE_PRIVATE)
        val urlBox = EditText(this).apply {
            hint = "https://your-server.example.com"
            setText(cobaltUrl())
            setSingleLine(true)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
        }
        val keyBox = EditText(this).apply {
            hint = "API key (leave empty if none)"
            setText(prefs.getString("cobalt_key", "") ?: "")
            setSingleLine(true)
        }
        val lay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad / 2, pad, 0)
            addView(urlBox)
            addView(keyBox)
        }
        AlertDialog.Builder(this)
            .setTitle("Download server (cobalt)")
            .setMessage("Address of your own cobalt server. It downloads Instagram / Facebook posts for you, so no login is needed here.")
            .setView(lay)
            .setPositiveButton("Save") { _, _ ->
                var u = urlBox.text.toString().trim().trimEnd('/')
                if (u.isNotEmpty() && !u.startsWith("http")) u = "https://$u"
                prefs.edit().putString("cobalt_url", u).putString("cobalt_key", keyBox.text.toString().trim()).apply()
                done()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    /** Asks the person's own cobalt server (https://github.com/imputnet/cobalt) for the file behind a link. */
    private fun cobalt(page: String): PageInfo? {
        val base = cobaltUrl()
        if (base.isEmpty()) return null
        try {
            val c = URL("$base/").openConnection() as HttpURLConnection
            c.requestMethod = "POST"
            c.doOutput = true
            c.connectTimeout = 15000
            c.readTimeout = 60000
            c.setRequestProperty("Accept", "application/json")
            c.setRequestProperty("Content-Type", "application/json")
            val key = getSharedPreferences("vidro", MODE_PRIVATE).getString("cobalt_key", "")?.trim().orEmpty()
            if (key.isNotEmpty()) c.setRequestProperty("Authorization", "Api-Key $key")
            c.outputStream.use { it.write(org.json.JSONObject().put("url", page).toString().toByteArray()) }
            val code = c.responseCode
            val txt = (if (code in 200..299) c.inputStream else c.errorStream)
                ?.bufferedReader()?.use { it.readText() } ?: return null
            c.disconnect()
            val j = org.json.JSONObject(txt)
            val title = j.optString("filename").substringBeforeLast('.').ifBlank { "Download" }.take(100)
            when (j.optString("status")) {
                "tunnel", "redirect" -> {
                    val u = j.optString("url")
                    return if (u.startsWith("http")) PageInfo(title, "", u, null) else null
                }
                "picker" -> {
                    val arr = j.optJSONArray("picker") ?: return null
                    val photos = ArrayList<String>()
                    var firstVideo = ""
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val u = o.optString("url")
                        if (!u.startsWith("http")) continue
                        if (o.optString("type") == "photo") photos.add(u)
                        else if (firstVideo.isEmpty()) firstVideo = u
                    }
                    if (photos.isNotEmpty()) return PageInfo(title, photos[0], null, Slide(title, photos, "", "", page))
                    if (firstVideo.isNotEmpty()) return PageInfo(title, "", firstVideo, null)
                    return null
                }
            }
            return null
        } catch (e: Exception) {
            return null
        }
    }

    /** Instagram through its own web API. Needs the person to be logged in to Instagram in this app's browser (cookies are shared). */
    private fun igApi(page: String): PageInfo? {
        try {
            val code = Regex("instagram\\.com/(?:[^/?#]+/)?(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)").find(page)
                ?.groupValues?.get(1) ?: return null
            val alpha = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
            var id = java.math.BigInteger.ZERO
            for (ch in code) {
                val k = alpha.indexOf(ch)
                if (k < 0) return null
                id = id.multiply(java.math.BigInteger.valueOf(64)).add(java.math.BigInteger.valueOf(k.toLong()))
            }
            val c = open("https://www.instagram.com/api/v1/media/$id/info/", "https://www.instagram.com/")
            c.setRequestProperty("X-IG-App-ID", "936619743392459")
            c.setRequestProperty("X-Requested-With", "XMLHttpRequest")
            c.setRequestProperty("Accept", "application/json")
            val txt = try {
                if (c.responseCode !in 200..299) return null
                c.inputStream.bufferedReader().use { it.readText() }
            } finally {
                c.disconnect()
            }
            val item = org.json.JSONObject(txt).optJSONArray("items")?.optJSONObject(0) ?: return null
            val title = (item.optJSONObject("caption")?.optString("text") ?: "").ifBlank { "Instagram" }.take(100)
            fun img(o: org.json.JSONObject) = o.optJSONObject("image_versions2")?.optJSONArray("candidates")
                ?.optJSONObject(0)?.optString("url") ?: ""
            fun vid(o: org.json.JSONObject) = o.optJSONArray("video_versions")?.optJSONObject(0)?.optString("url") ?: ""
            val cm = item.optJSONArray("carousel_media")
            if (cm != null && cm.length() > 0) {
                val photos = ArrayList<String>()
                var firstVideo = ""
                for (i in 0 until cm.length()) {
                    val o = cm.optJSONObject(i) ?: continue
                    val v = vid(o)
                    if (v.startsWith("http")) { if (firstVideo.isEmpty()) firstVideo = v; continue }
                    val u = img(o)
                    if (u.startsWith("http")) photos.add(u)
                }
                if (photos.isNotEmpty()) return PageInfo(title, photos[0], null, Slide(title, photos, "", "", page))
                if (firstVideo.isNotEmpty()) return PageInfo(title, img(item), firstVideo, null)
                return null
            }
            val v = vid(item)
            if (v.startsWith("http")) return PageInfo(title, img(item), v, null)
            val u = img(item)
            if (u.startsWith("http")) return PageInfo(title, u, null, Slide(title, listOf(u), "", "", page))
            return null
        } catch (e: Exception) {
            return null
        }
    }

    /** X / Twitter pages are an empty shell for apps, so ask the fxtwitter API for the real photos and video. */
    private fun fxTwitter(page: String): PageInfo? {
        try {
            val m = Regex("(?:twitter|x)\\.com/([^/?#]+)/status(?:es)?/(\\d+)").find(page) ?: return null
            val txt = fetchText("https://api.fxtwitter.com/${m.groupValues[1]}/status/${m.groupValues[2]}", "")
            val tw = org.json.JSONObject(txt).optJSONObject("tweet") ?: return null
            val media = tw.optJSONObject("media") ?: return null
            val title = tw.optString("text").ifBlank { "Post" }.take(100)
            val vids = media.optJSONArray("videos")
            if (vids != null && vids.length() > 0) {
                val v = vids.optJSONObject(0)
                val u = v?.optString("url") ?: ""
                if (u.startsWith("http")) return PageInfo(title, v?.optString("thumbnail_url") ?: "", u, null)
            }
            val ph = media.optJSONArray("photos")
            if (ph != null && ph.length() > 0) {
                val imgs = ArrayList<String>()
                for (i in 0 until ph.length()) {
                    val u = ph.optJSONObject(i)?.optString("url") ?: ""
                    if (u.startsWith("http")) imgs.add(u)
                }
                if (imgs.isNotEmpty()) return PageInfo(title, imgs[0], null, Slide(title, imgs, "", "", page))
            }
            return null
        } catch (e: Exception) {
            return null
        }
    }

    /** The TikTok stream WITHOUT watermark. "downloadAddr" is the watermarked copy, so it is never used here. */
    private fun findTikTokVideo(html: String): String? {
        val t = html.replace("\\/", "/").replace("\\u0026", "&").replace("\\u002F", "/").replace("&amp;", "&")
        val pats = listOf(
            "\"playAddr\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"PlayAddr\"\\s*:\\s*\\{[^}]*?\"UrlList\"\\s*:\\s*\\[\\s*\"(https?://[^\"]+)\""
        )
        for (p in pats) {
            for (m in Regex(p).findAll(t)) {
                val u = m.groupValues[1]
                if (!isAdUrl(u)) return u
            }
        }
        return null
    }

    private fun htmlDecode(s: String) = s.replace("&amp;", "&").replace("&quot;", "\"").replace("&#39;", "'")
        .replace("&#x27;", "'").replace("&lt;", "<").replace("&gt;", ">")

    private fun metaOf(html: String, prop: String): String? {
        val a = Regex("<meta[^>]+(?:property|name)=\"$prop\"[^>]+content=\"([^\"]*)\"", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)
        val b = Regex("<meta[^>]+content=\"([^\"]*)\"[^>]+(?:property|name)=\"$prop\"", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)
        return (a ?: b)?.let { htmlDecode(it).trim() }?.takeIf { it.isNotEmpty() }
    }

    private fun inspect(page: String): PageInfo? {
        val host0 = (Uri.parse(page).host ?: "").lowercase()
        val isTt = host0 == "tiktok.com" || host0.endsWith(".tiktok.com")
        val isTw = host0 == "x.com" || host0.endsWith(".x.com") || host0 == "twitter.com" || host0.endsWith(".twitter.com")
        if (isTw) fxTwitter(page)?.let { return it }
        if (host0 == "instagram.com" || host0.endsWith(".instagram.com")) igApi(page)?.let { return it }
        val isFb = host0 == "facebook.com" || host0.endsWith(".facebook.com") || host0 == "fb.watch" ||
            host0 == "fb.com" || host0.endsWith(".fb.com")
        val isIg = host0 == "instagram.com" || host0.endsWith(".instagram.com")
        val html = (try { fetchHtml(page) } catch (e: Exception) { null })
            ?: (if (isFb || isIg) "" else return (if (isTt) tikwm(page) else null))
        if (isTt) TikTokAvatar.learnFrom(html)
        val title = metaOf(html, "og:title")
            ?: Regex("<title[^>]*>(.*?)</title>", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))
                .find(html)?.groupValues?.get(1)?.let { htmlDecode(it).trim() } ?: ""
        val image = metaOf(html, "og:image")
            ?: metaOf(html, "twitter:image")
            ?: metaOf(html, "twitter:image:src")
            ?: metaOf(html, "image")
            ?: ""
        var slide: Slide? = null
        if (html.contains("imagePost")) {
            val m = Regex("<script[^>]*id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\"[^>]*>(.*?)</script>",
                RegexOption.DOT_MATCHES_ALL).find(html)
            if (m != null) slide = slideFromJson(m.groupValues[1], page)
        }
        var video: String? = null
        var embedHtml: String? = null
        if (slide == null) {
            if (isTt) {
                video = findTikTokVideo(html)
                if (video == null) {
                    val alt = tikwm(page)
                    if (alt != null) return alt
                }
            }
            if (video == null) video = findVideo(html)
            if (video == null && (isFb || isIg)) {
                // public posts: the link-preview crawler and the plain phone page often hold the video even when the normal page asks for a login
                val agents = listOf(
                    "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)",
                    "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36",
                    "Mozilla/5.0 (compatible; Twitterbot/1.0)"
                )
                for (ag in agents) {
                    val h2 = try { fetchHtml(page, ag) } catch (e: Exception) { null } ?: continue
                    video = findVideo(h2)
                    if (video != null) break
                }
            }
            if (video == null && isIg) {
                // Instagram hides posts behind a login, but the public embed page of a post still holds the video / pictures
                val code = Regex("instagram\\.com/(?:[^/?#]+/)?(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)").find(page)?.groupValues?.get(1)
                if (code != null) {
                    val h2 = try { fetchHtml("https://www.instagram.com/p/$code/embed/captioned/") } catch (e: Exception) { null }
                    if (h2 != null) {
                        val clean = h2.replace("\\\\\\\"", "\"").replace("\\\"", "\"")
                            .replace("\\\\/", "/").replace("\\/", "/").replace("\\\\u0026", "&").replace("\\u0026", "&")
                        video = findVideo(clean)
                        if (video == null) embedHtml = clean
                    }
                }
            }
            if (video == null && isFb) {
                // Facebook shows a login page to normal browsers; its own link-preview robot and the mobile site still get the video address
                val tries = listOf(
                    page to "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uiatag.php)",
                    page.replace("://www.facebook.com", "://m.facebook.com").replace("://facebook.com", "://m.facebook.com") to
                        "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36"
                )
                for ((u, agent) in tries) {
                    val h2 = (try { fetchHtml(u, agent) } catch (e: Exception) { null }) ?: continue
                    video = findVideo(h2)
                    if (video != null) break
                }
            }
        }
        if (slide == null && video == null) {
            // photo posts without a video (Instagram carousel, a single picture...)
            val host = (Uri.parse(page).host ?: "").lowercase()
            val social = listOf("instagram.com", "facebook.com", "fb.com", "fb.watch", "twitter.com",
                "x.com", "pinterest.com", "pin.it", "reddit.com", "redd.it", "threads.net",
                "snapchat.com", "tumblr.com", "linkedin.com").any { host == it || host.endsWith("." + it) }
            // Public post pages often expose their primary image through Open Graph / Twitter metadata.
            // Some sites expose several carousel images in embedded JSON; collect common image fields too.
            if (social) {
                val t = (html + (embedHtml ?: "")).replace("\\/", "/").replace("\\u0026", "&")
                    .replace("\\u002F", "/").replace("&amp;", "&")
                val seen = HashSet<String>()
                val imgs = ArrayList<String>()
                val junk = listOf("rsrc.php", "profile_pic", "/emoji", "avatar", "s150x150", "p50x50", "s64x64", "static.cdninstagram.com")
                fun add(raw: String) {
                    val u = htmlDecode(raw).replace("\\u0026", "&")
                    if (!u.startsWith("http")) return
                    val low = u.lowercase()
                    if (junk.any { low.contains(it) }) return
                    if (seen.add(u.substringBefore('?'))) imgs.add(u)
                }
                // Instagram and several other sites keep every carousel picture in the page json
                val patterns = listOf(
                    "\"display_url\"\\s*:\\s*\"(https?://[^\"]+)\"",
                    "\"image_url\"\\s*:\\s*\"(https?://[^\"]+)\"",
                    "\"imageUrl\"\\s*:\\s*\"(https?://[^\"]+)\"",
                    "\"original\"\\s*:\\s*\"(https?://[^\"]+\\.(?:jpg|jpeg|png|webp)(?:\\?[^\"]*)?)\"",
                    "<img[^>]+class=\"EmbeddedMediaImage\"[^>]+src=\"(https?://[^\"]+)\""
                )
                for (pattern in patterns) {
                    for (m in Regex(pattern, RegexOption.IGNORE_CASE).findAll(t)) {
                        add(m.groupValues[1])
                        if (imgs.size >= 20) break
                    }
                    if (imgs.size >= 20) break
                }
                // the page picture (og:image) is only a small copy, so use it when the json gave nothing
                if (imgs.isEmpty()) {
                    listOf("og:image", "twitter:image", "twitter:image:src").mapNotNull { metaOf(html, it) }.forEach { add(it) }
                }
                if (imgs.isNotEmpty()) {
                    val list = imgs.take(20)
                    return PageInfo(title, list.first(), null,
                        Slide(title.ifBlank { "Photos" }.take(100), list, "", "", page))
                }
            }
            return null
        }
        return PageInfo(title, image, video, slide)
    }

    /** Looks for the video address inside the source of a social media post (TikTok, Facebook, Instagram, Twitter...). */
    private fun findVideo(html: String): String? {
        val t = html.replace("\\/", "/").replace("\\u0026", "&").replace("\\u002F", "/").replace("\\u0025", "%").replace("&amp;", "&")
        val pats = listOf(
            "\"hd_src_no_ratelimit\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"browser_native_hd_url\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"hd_src\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"playable_url_quality_hd\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"sd_src\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"sd_src_no_ratelimit\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"browser_native_sd_url\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"playable_url\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"playAddr\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "\"video_url\"\\s*:\\s*\"(https?://[^\"]+)\"",
            "property=\"og:video(?::secure_url|:url)?\"\\s+content=\"(https?://[^\"]+)\"",
            "content=\"(https?://[^\"]+)\"\\s+property=\"og:video(?::secure_url|:url)?\"",
            "\"contentUrl\"\\s*:\\s*\"(https?://[^\"]+\\.(?:mp4|m3u8)[^\"]*)\"",
            "<source[^>]+src=\"(https?://[^\"]+)\"",
            "<video[^>]+src=\"(https?://[^\"]+)\"",
            "\"downloadAddr\"\\s*:\\s*\"(https?://[^\"]+)\""   // watermarked copy: last resort only
        )
        for (p in pats) {
            val m = Regex(p).find(t) ?: continue
            val u = m.groupValues[1]
            if (!isAdUrl(u)) return u
        }
        return null
    }

    private var watchId = 0

    /** After a pasted link opens: keep pressing play (muted) until a video is detected, then open its download page. */
    private fun watchForVideo() {
        val id = ++watchId
        web.settings.mediaPlaybackRequiresUserGesture = false
        var ticks = 0
        var hit = -1
        lateinit var step: Runnable
        step = Runnable {
            if (id == watchId) {
                ticks++
                val vis = visible()
                if (vis.isNotEmpty() && hit < 0) hit = ticks
                if (hit >= 0 && ticks - hit >= 2) {
                    web.settings.mediaPlaybackRequiresUserGesture = true
                    openDetail(vis.maxByOrNull { key(it) } ?: vis.last())
                } else if (ticks >= 30) {
                    web.settings.mediaPlaybackRequiresUserGesture = true
                    toast("Could not find a video on this page. Play it once, then tap Found video.")
                } else {
                    web.evaluateJavascript(
                        "(function(){try{var v=document.querySelectorAll('video');for(var i=0;i<v.length;i++){" +
                            "v[i].muted=true;var p=v[i].play();if(p&&p.catch)p.catch(function(){});}}catch(e){}})()", null)
                    web.postDelayed(step, 1000)
                }
            }
        }
        web.postDelayed(step, 2500)
    }

    private fun startDownload(v: Video, plOverride: String? = null, q: String? = null, title: String? = null) {
        val dk = normKey(v.url) + "|" + (q ?: "")
        if (!activeKeys.add(dk)) {
            toast("This video is already downloading")
            return
        }
        val type = if (isHls(v)) "M3U8" else "MP4"
        val dl = if (!title.isNullOrEmpty()) Dl(title).also { it.sub = type + (if (q != null) " " + q else "") }
        else Dl(type + (if (q != null) " " + q else "") + " • " + (Uri.parse(v.url).lastPathSegment ?: v.url).take(40))
        val fn = title?.let { safeFileName(it, 80, "") }?.ifEmpty { null }
        dl.fileName = if (fn.isNullOrEmpty()) null else fn
        dl.folder = siteFolder(if (v.referer.isNotEmpty()) v.referer else v.url)
        dl.retry = { startDownload(v, plOverride, q, title) }
        downloads.add(dl)
        refreshStatus()
        if (active.getAndIncrement() == 0) {
            startForegroundService(Intent(this, KeepAliveService::class.java))
        }
        thread {
            var gotSlot = false
            try {
                waitSlot(dl)
                gotSlot = true
                withRetry(dl) { if (isHls(v)) downloadHls(v, dl, plOverride) else downloadDirect(v, dl) }
                dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
                dl.state = 1
                notifyDone("Download complete (Downloads/VideoSaver)", dl)
            } catch (e: DlCancelled) {
                removePartial(dl)
                Store.downloads.remove(dl)
            } catch (e: Exception) {
                removePartial(dl)
                dl.text = "Failed. ${Err.text(applicationContext, e)}"
                dl.state = 2
                notifyDone("Download failed. ${Err.text(applicationContext, e)}")
                ui { toast(Err.text(applicationContext, e)) }
            } finally {
                if (gotSlot) Store.slots.release()
                activeKeys.remove(dk)
                refreshStatus()
                if (active.decrementAndGet() == 0) {
                    stopService(Intent(applicationContext, KeepAliveService::class.java))
                }
            }
        }
    }

    private fun open(url: String, referer: String, readMs: Int = 60000): HttpURLConnection {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 20000
        c.readTimeout = readMs
        c.instanceFollowRedirects = true
        c.setRequestProperty("User-Agent", ua)
        if (referer.isNotEmpty()) c.setRequestProperty("Referer", referer)
        CookieManager.getInstance().getCookie(url)?.let { c.setRequestProperty("Cookie", it) }
        return c
    }

    /** A failed download must not leave an empty / half file in Downloads. */
    private fun removePartial(dl: Dl) {
        if (dl.uri.isEmpty()) return
        try { contentResolver.delete(Uri.parse(dl.uri), null, null) } catch (x: Exception) { }
        dl.uri = ""
    }

    private fun createUri(ext: String, mime: String, name: String? = null, dl: Dl? = null): Uri {
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, (name ?: dl?.fileName ?: "video_${System.currentTimeMillis()}") + ".$ext")
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver" +
                (if (!dl?.folder.isNullOrEmpty()) "/" + dl?.folder else ""))
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw Exception("Could not create file")
        if (dl != null) {
            dl.uri = uri.toString()
            dl.mime = mime
        }
        return uri
    }

    private fun createOut(ext: String, mime: String, name: String? = null, dl: Dl? = null): OutputStream {
        val uri = createUri(ext, mime, name, dl)
        return contentResolver.openOutputStream(uri) ?: throw Exception("Could not open file")
    }

    private fun pipe(url: String, ref: String, out: OutputStream, dl: Dl? = null, showProgress: Boolean = true, readMs: Int = 60000) {
        val c = open(url, ref, readMs)
        if (c.responseCode !in 200..299) throw Exception("HTTP ${c.responseCode}")
        val len = c.contentLengthLong
        c.inputStream.use { inp ->
            val buf = ByteArray(256 * 1024)
            var total = 0L
            var lastMb = -1L
            var n = inp.read(buf)
            while (n >= 0) {
                dl?.checkpoint()
                out.write(buf, 0, n)
                total += n
                var changed = false
                if (dl != null) changed = dl.addAndFeed(n)
                val mb = total / 1048576
                if (dl != null && showProgress && (mb != lastMb || changed)) {
                    lastMb = mb
                    val t = if (len > 0) "${total * 100 / len}% ($mb / ${len / 1048576} MB)" else "$mb MB"
                    progress(dl, t)
                } else if (dl != null && changed && dl.base.isNotEmpty()) {
                    progress(dl, dl.base)
                }
                n = inp.read(buf)
            }
        }
    }

    /** File size when the server supports ranged requests, otherwise -1. */
    private fun probeRange(v: Video): Long = try {
        val c = open(v.url, v.referer)
        c.setRequestProperty("Range", "bytes=0-0")
        val total = if (c.responseCode == 206)
            c.getHeaderField("Content-Range")?.substringAfterLast("/")?.toLongOrNull() ?: -1L
        else -1L
        c.disconnect()
        total
    } catch (e: Exception) {
        -1L
    }

    private fun fetchRange(url: String, ref: String, ch: FileChannel, start: Long, end: Long,
                           dl: Dl, got: AtomicLong, lastMb: AtomicLong, total: Long) {
        var attempt = 0
        while (true) {
            var mine = 0L
            try {
                val c = open(url, ref)
                c.setRequestProperty("Range", "bytes=$start-$end")
                if (c.responseCode != 206) throw Exception("HTTP ${c.responseCode}")
                c.inputStream.use { inp ->
                    val buf = ByteArray(256 * 1024)
                    var n = inp.read(buf)
                    while (n >= 0) {
                        dl.checkpoint()
                        writeFully(ch, buf, n, start + mine)
                        mine += n
                        val g = got.addAndGet(n.toLong())
                        val changed = dl.addAndFeed(n)
                        val mb = g / 1048576
                        if (changed || lastMb.getAndSet(mb) != mb) {
                            progress(dl, "${g * 100 / total}% ($mb / ${total / 1048576} MB)")
                        }
                        n = inp.read(buf)
                    }
                }
                if (mine != end - start + 1) throw Exception("Incomplete part")
                return
            } catch (e: Exception) {
                got.addAndGet(-mine)
                if (++attempt >= 3) throw e
                Thread.sleep(400)
            }
        }
    }

    /** Downloads the file in several ranged parts at once (same bytes, so the quality is unchanged). */
    private fun downloadParallel(v: Video, dl: Dl, ext: String, total: Long) {
        val chunk = if (total >= 16L * 1048576) 2L * 1048576 else maxOf(256L * 1024, total / 8)   // small parts, many at once
        val chunks = ((total + chunk - 1) / chunk).toInt()
        // after a network error the same file is opened again and only the missing parts are fetched
        var done = dl.doneChunks
        val resume = done != null && done.size == chunks && dl.dTotal == total && dl.uri.isNotEmpty()
        val uri = if (resume) Uri.parse(dl.uri) else createUri(ext, "video/$ext", null, dl)
        if (!resume) { done = BooleanArray(chunks); dl.doneChunks = done; dl.dTotal = total }
        val doneArr = done!!
        var startBytes = 0L
        if (resume) for (i in 0 until chunks) if (doneArr[i]) startBytes += minOf(total, (i + 1) * chunk) - i * chunk
        dl.bytes = startBytes
        var pfd: ParcelFileDescriptor? = null
        try {
            val fd = contentResolver.openFileDescriptor(uri, "rw") ?: throw Exception("Could not open file")
            pfd = fd
            val ch = FileOutputStream(fd.fileDescriptor).channel
            val next = AtomicInteger(0)
            val got = AtomicLong(startBytes)
            val lastMb = AtomicLong(-1)
            val fail = AtomicReference<Throwable?>(null)
            val workers = (1..minOf(16, chunks)).map {
                thread {
                    try {
                        while (fail.get() == null) {
                            val i = next.getAndIncrement()
                            if (i >= chunks) break
                            if (doneArr[i]) continue
                            val st = i * chunk
                            val en = minOf(total, st + chunk) - 1
                            fetchRange(v.url, v.referer, ch, st, en, dl, got, lastMb, total)
                            doneArr[i] = true
                        }
                    } catch (e: Throwable) {
                        fail.compareAndSet(null, e)
                    }
                }
            }
            workers.forEach { it.join() }
            fail.get()?.let { throw it }
        } catch (e: Throwable) {
            // the file stays so the next attempt can continue; it is removed when the download finally fails or is cancelled
            throw e
        } finally {
            try { pfd?.close() } catch (x: Exception) { }
        }
    }

    private fun downloadDirect(v: Video, dl: Dl) {
        val ext = if (v.url.substringBefore("?").lowercase().endsWith(".webm")) "webm" else "mp4"
        val total = probeRange(v)
        if (total >= 1048576L) {
            try {
                downloadParallel(v, dl, ext, total)
                return
            } catch (e: Exception) {
                // some parts already arrived: it is a network problem, so let the retry continue from there
                if (dl.doneChunks?.any { it } == true) throw e
                // server refused parallel parts: fall back to one normal connection
                removePartial(dl)
                dl.doneChunks = null
                dl.bytes = 0
            }
        }
        createOut(ext, "video/$ext", null, dl).use { out ->
            pipe(v.url, v.referer, out, dl)
        }
    }

    private fun fetchText(url: String, ref: String): String {
        val c = open(url, ref)
        if (c.responseCode !in 200..299) throw Exception("HTTP ${c.responseCode}")
        return c.inputStream.bufferedReader().use { it.readText() }
    }

    private fun resolve(base: String, ref: String): String = URL(URL(base), ref).toString()

    private fun fetchSeg(url: String, ref: String, f: File, dl: Dl): File {
        var last: Exception? = null
        for (attempt in 1..5) {
            dl.checkpoint()
            try {
                f.outputStream().use { pipe(url, ref, it, dl, false, 20000) }
                return f
            } catch (e: Exception) {
                last = e
                Thread.sleep(500L * attempt)
            }
        }
        throw last ?: Exception("Segment download failed")
    }

    private fun downloadHls(v: Video, dl: Dl, plOverride: String? = null, sink: File? = null) {
        var plUrl = plOverride ?: v.url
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
            if (bestUrl.isEmpty()) throw Exception("Playlist not found")
            plUrl = resolve(plUrl, bestUrl)
            text = fetchText(plUrl, v.referer)
        }

        if (text.lines().any { it.startsWith("#EXT-X-KEY") && !it.contains("METHOD=NONE") }) {
            throw Exception("This video is encrypted and not supported")
        }

        val segs = text.lines().map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") }
            .map { resolve(plUrl, it) }
        if (segs.isEmpty()) throw Exception("No video segments found")

        val mapUri = Regex("#EXT-X-MAP:.*URI=\"([^\"]+)\"").find(text)?.groupValues?.get(1)
        val ext = if (mapUri != null) "mp4" else "ts"
        val mime = if (mapUri != null) "video/mp4" else "video/mp2t"

        // after a network error: keep the saved file and carry on with the next part
        var start = 0
        var outS: OutputStream? = null
        if (sink == null && dl.hlsDone > 0 && dl.hlsTotal == segs.size && dl.uri.isNotEmpty()) {
            outS = try { contentResolver.openOutputStream(Uri.parse(dl.uri), "wa") } catch (e: Exception) { null }
            if (outS != null) start = dl.hlsDone
        }
        if (outS == null) {
            if (sink == null) { removePartial(dl); dl.hlsDone = 0; dl.bytes = 0 }
            outS = if (sink != null) java.io.FileOutputStream(sink) else createOut(ext, mime, null, dl)
        }
        if (sink == null) dl.hlsTotal = segs.size
        outS.use { out ->
            if (start == 0 && mapUri != null) pipe(resolve(plUrl, mapUri), v.referer, out, dl, false)
            val pool = java.util.concurrent.Executors.newFixedThreadPool(24)
            val tmpDir = File(cacheDir, "hls_${System.nanoTime()}").apply { mkdirs() }
            try {
                val futures = HashMap<Int, java.util.concurrent.Future<File>>()
                var submitted = start
                val doneCnt = AtomicInteger(start)
                val shownPct = AtomicInteger(-1)
                fun submit() {
                    val i = submitted++
                    futures[i] = (pool.submit(java.util.concurrent.Callable {
                        val f = fetchSeg(segs[i], v.referer, File(tmpDir, "s$i"), dl)
                        // percent only (no "Part x / y"), updated as soon as any part finishes
                        val pct = doneCnt.incrementAndGet() * 100 / segs.size
                        if (shownPct.getAndSet(pct) != pct) {
                            dl.percent = pct
                            progress(dl, "$pct%")
                        }
                        f
                    }))
                }
                while (submitted < minOf(start + 64, segs.size)) submit()
                for (idx in start until segs.size) {
                    dl.checkpoint()
                    val f = try {
                        futures[idx]!!.get()
                    } catch (e: java.util.concurrent.ExecutionException) {
                        val cz = e.cause
                        if (cz is DlCancelled) throw cz
                        throw Exception(cz?.message ?: "Segment download failed")
                    }
                    f.inputStream().use { it.copyTo(out, 1048576) }
                    f.delete()
                    futures.remove(idx)
                    if (sink == null) dl.hlsDone = idx + 1
                    if (submitted < segs.size) submit()
                }
            } finally {
                pool.shutdownNow()
                tmpDir.deleteRecursively()
            }
        }
    }
}

/** Running downloads of the whole app (shared by every MainActivity instance, so a recreated screen does not stop the service). */
object DlCount { val n = java.util.concurrent.atomic.AtomicInteger(0) }
