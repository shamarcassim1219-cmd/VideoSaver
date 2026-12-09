package com.shamar.videosaver

import android.content.Context
import com.yausername.aria2c.Aria2c
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import org.json.JSONObject
import java.io.File
import kotlin.concurrent.thread

/**
 * yt-dlp (bundled by the youtubedl-android library) for Facebook, Instagram and TikTok links.
 * It lists the real qualities of a post and downloads the original file. For TikTok the watermarked
 * "download" copy is never picked.
 */
object YtDlp {
    /** One quality the person can pick. [selector] is the yt-dlp -f expression for it. */
    /**
     * [direct] is the file link itself when this quality is one plain MP4 with sound (no merge needed): the app then
     * downloads it in many parts at once, which is much faster than one connection. Empty = let yt-dlp do it.
     */
    class Fmt(val label: String, val height: Int, val size: Long, val selector: String,
              val direct: String = "", val referer: String = "")

    class Info(
        val site: String,
        val title: String,
        val thumb: String,
        val duration: Double,
        val fmts: List<Fmt>,
        /** The creator of the post (TikTok): display name and @handle, "" when unknown. */
        val uploader: String = "",
        val handle: String = "",
        /** link of the creator's profile / page (TikTok, Instagram, Facebook), "" when unknown */
        val profileUrl: String = "",
        /** the song the post uses, when the site tells it (YouTube music, some Instagram / Facebook reels) */
        val track: String = "",
        val artist: String = ""
    )

    /** One video of a creator's profile page. [thumb] can be "" (the profile screen then asks TikTok for it). */
    class Entry(
        val id: String, val url: String, val title: String, val thumb: String, val views: Long, val duration: Double,
        /** plain MP4 address when the source already knows it (tikwm), else "" */
        val play: String = "",
        /** a photo post (slideshow): it opens on the download page, not in the player */
        val photo: Boolean = false
    )

    private val handleRe = Regex("tiktok\\.com/@([A-Za-z0-9._]+)")
    /** How many videos the first page of a profile holds (small = it arrives fast; more are read while scrolling). */
    const val FIRST_PAGE = 12
    private val firstPages = java.util.concurrent.ConcurrentHashMap<String, java.util.concurrent.CompletableFuture<List<Entry>>>()

    /** Starts reading a creator's first page in the background, so the profile screen can open with it already there. */
    fun prefetchProfile(ctx: Context, profileUrl: String, handle: String) {
        val f = java.util.concurrent.CompletableFuture<List<Entry>>()
        if (firstPages.putIfAbsent(profileUrl, f) != null) return
        val app = ctx.applicationContext
        thread(isDaemon = true) {
            try {
                val r = profile(app, profileUrl, handle, 1, FIRST_PAGE)
                if (r.isEmpty()) firstPages.remove(profileUrl)
                f.complete(r)
            } catch (e: Throwable) {
                firstPages.remove(profileUrl)   // a failed read is tried again next time
                f.completeExceptionally(e)
            }
        }
    }

    /** The first page: from the background read when it exists (waits for it), otherwise read now. */
    fun profileFirstPage(ctx: Context, profileUrl: String, handle: String): List<Entry> {
        prefetchProfile(ctx, profileUrl, handle)
        val f = firstPages[profileUrl] ?: return profile(ctx, profileUrl, handle, 1, FIRST_PAGE)
        try {
            return f.get(90, java.util.concurrent.TimeUnit.SECONDS)
        } catch (e: java.util.concurrent.ExecutionException) {
            throw e.cause ?: e
        }
    }

    fun tiktokHandle(s: String): String = handleRe.find(s)?.groupValues?.get(1) ?: ""

    @Volatile private var ready = false
    /** aria2c (many connections for one file) is available. If it fails to start, yt-dlp's own downloader is used. */
    @Volatile private var ariaReady = false

    /** Starts yt-dlp (and its update) in the background when the app opens, so the first link does not wait for it. */
    fun warmUp(ctx: Context) {
        thread(isDaemon = true) { try { ensure(ctx) } catch (e: Throwable) { } }
    }

    // the same link opened again (clipboard question, then Paste, then Download) answers at once for 10 minutes
    private val infoCache = HashMap<String, Pair<Long, Info>>()
    @Synchronized private fun cachedInfo(url: String): Info? {
        val e = infoCache[url] ?: return null
        return if (System.currentTimeMillis() - e.first < 600_000L) e.second else { infoCache.remove(url); null }
    }
    @Synchronized private fun rememberInfo(url: String, i: Info) {
        if (infoCache.size > 20) infoCache.clear()
        infoCache[url] = Pair(System.currentTimeMillis(), i)
    }

    /** The last error yt-dlp gave for a link (shown to the person when nothing could read the link). */
    @Volatile var lastError: String = ""

    private fun shortError(e: Throwable): String {
        val m = e.message ?: e.javaClass.simpleName
        val line = m.lines().lastOrNull { it.isNotBlank() } ?: m
        return line.removePrefix("ERROR:").trim().take(200)
    }

    /**
     * Instagram / Facebook often only give the video to a logged-in person. When the person logged in once in the
     * in-app browser, those cookies are handed to yt-dlp as a cookies.txt file.
     */
    private fun addCookies(ctx: Context, req: YoutubeDLRequest, url: String) {
        try {
            val host = android.net.Uri.parse(url).host ?: return
            val raw = android.webkit.CookieManager.getInstance().getCookie(url) ?: return
            if (raw.isBlank()) return
            val dom = "." + host.removePrefix("www.").removePrefix("m.")
            val sb = StringBuilder("# Netscape HTTP Cookie File\n")
            for (part in raw.split(";")) {
                val kv = part.trim()
                val i = kv.indexOf('=')
                if (i <= 0) continue
                sb.append(dom).append("\tTRUE\t/\tTRUE\t0\t").append(kv.substring(0, i)).append('\t').append(kv.substring(i + 1)).append('\n')
            }
            val f = File(ctx.cacheDir, "ytdlp_cookies.txt")
            f.writeText(sb.toString())
            req.addOption("--cookies", f.absolutePath)
        } catch (e: Exception) { }
    }

    /** Makes sure yt-dlp and ffmpeg are unpacked (the video tools use the same ffmpeg). */
    fun prepare(ctx: Context) = ensure(ctx)

    @Synchronized private fun ensure(ctx: Context) {
        if (ready) return
        val app = ctx.applicationContext
        YoutubeDL.getInstance().init(app)
        try { FFmpeg.getInstance().init(app) } catch (e: Exception) { }
        try { Aria2c.getInstance().init(app); ariaReady = true } catch (e: Throwable) { ariaReady = false }
        ready = true
        // keep yt-dlp fresh in the background (Facebook / Instagram change often and old yt-dlp stops working)
        val sp = app.getSharedPreferences("ytdlp", Context.MODE_PRIVATE)
        // nightly yt-dlp: fixes for TikTok / Facebook / Instagram changes come within a day, so check often
        if (System.currentTimeMillis() - sp.getLong("upd", 0L) > 6L * 3600 * 1000) {
            thread(isDaemon = true) { updateNow(app) }
        }
    }

    /** Runs (readers) must never overlap with an update or a repair of the yt-dlp file (writer). */
    private val execLock = java.util.concurrent.locks.ReentrantReadWriteLock()
    @Volatile private var updatedThisRun = false

    private fun <T> shared(block: () -> T): T {
        val l = execLock.readLock()
        l.lock()
        try { return block() } finally { l.unlock() }
    }

    /**
     * Downloads the newest yt-dlp and checks that it starts. If the new file is broken it is thrown away and the
     * bundled copy is put back (and updating is switched off, so the app keeps working). Returns true when updated.
     */
    private fun updateNow(app: Context): Boolean {
        val sp = app.getSharedPreferences("ytdlp", Context.MODE_PRIVATE)
        if (sp.getBoolean("noupd", false)) return false
        val l = execLock.writeLock()
        // never queue behind a running download / link check: a waiting writer made every new link wait too
        // (that was the "Getting the video..." that never ended). Busy now = try the update another time.
        if (!l.tryLock()) return false
        try {
            // the nightly build has the newest site fixes; the stable one when nightly cannot be reached.
            // A slow / blocked connection must not freeze the app's downloads: give the update 45 s at most.
            val box = java.util.concurrent.atomic.AtomicReference<Throwable?>(null)
            val worker = thread(isDaemon = true) {
                try {
                    try { YoutubeDL.getInstance().updateYoutubeDL(app, YoutubeDL.UpdateChannel.NIGHTLY) }
                    catch (e: Throwable) { if (isBroken(e.message ?: "")) throw e; YoutubeDL.getInstance().updateYoutubeDL(app) }
                } catch (e: Throwable) { box.set(e) }
            }
            worker.join(45_000L)
            if (worker.isAlive) {
                // too slow: leave it, and do not try again for a while
                sp.edit().putLong("upd", System.currentTimeMillis()).apply()
                return false
            }
            box.get()?.let { throw it }
            val chk = YoutubeDLRequest(emptyList<String>())
            chk.addOption("--version")
            YoutubeDL.getInstance().execute(chk)
            sp.edit().putLong("upd", System.currentTimeMillis()).apply()
            updatedThisRun = true
            return true
        } catch (e: Throwable) {
            // the update left a file that does not start: back to the bundled yt-dlp
            if (isBroken(e.message ?: "")) {
                repair(app)
                sp.edit().putBoolean("noupd", true).apply()
            }
            return false
        } finally { l.unlock() }
    }

    /** The yt-dlp file is broken (an update was cut half way): delete it so the bundled copy is put back. */
    private fun repair(app: Context): Boolean {
        val l = execLock.writeLock()
        l.lock()
        try {
            File(app.noBackupFilesDir, "youtubedl-android/yt-dlp").deleteRecursively()
            // the library only unpacks its own copy once per process: let it do that again
            try {
                val f = YoutubeDL::class.java.getDeclaredField("initialized")
                f.isAccessible = true
                f.setBoolean(YoutubeDL.getInstance(), false)
            } catch (e: Throwable) { }
            YoutubeDL.getInstance().init(app)
            return true
        } catch (e: Throwable) {
            return false
        } finally { l.unlock() }
    }

    private fun isBroken(m: String): Boolean {
        val x = m.lowercase()
        return x.contains("zipimport") || x.contains("bad local file header") || x.contains("badzipfile") ||
            x.contains("not a zip file") || x.contains("can't open file") || x.contains("no module named")
    }

    private fun looksOutdated(m: String): Boolean {
        val x = m.lowercase()
        return x.contains("no video formats") || x.contains("unable to extract") || x.contains("report this issue") ||
            x.contains("unsupported url") || x.contains("confirm you are on the latest")
    }

    fun supports(host: String): Boolean =
        (listOf("facebook.com", "fb.watch", "fb.com", "instagram.com", "tiktok.com") + tubeSites)
            .any { host == it || host.endsWith(".$it") }

    /** Big video sites yt-dlp reads fully (every quality up to 1080p / 4K) and downloads in 16 parallel parts. */
    private val tubeSites = listOf("pornhub.com", "pornhub.org", "xhamster.com", "xhamster.desi", "xvideos.com", "xnxx.com",
        "redtube.com", "youporn.com", "spankbang.com", "eporner.com", "tube8.com", "txxx.com", "beeg.com", "porntrex.com",
        "dailymotion.com", "vimeo.com", "twitch.tv", "bilibili.com", "rumble.com")

    fun isTube(host: String) = tubeSites.any { host == it || host.endsWith(".$it") }

    private fun siteName(host: String): String = when {
        host.contains("tiktok") -> "TikTok"
        host.contains("instagram") -> "Instagram"
        host.contains("facebook") || host.contains("fb.") -> "Facebook"
        else -> host.removePrefix("www.").removePrefix("m.").substringBeforeLast('.')
            .replaceFirstChar { it.uppercase() }.ifBlank { "Video" }
    }

    /**
     * Asks yt-dlp what the link holds. Background thread only. Returns null when yt-dlp could not read it.
     * [generic] = any other website (a page found with Google...): no yt-dlp update is started just because the site is unknown.
     */
    fun info(ctx: Context, url: String, host: String, generic: Boolean = false, timeoutSec: Int = 90): Info? {
        lastError = ""
        cachedInfo(url)?.let { return it }
        try { ensure(ctx) } catch (e: Throwable) { lastError = shortError(e); throw e }
        val req = YoutubeDLRequest(url)
        req.addOption("--dump-single-json")
        req.addOption("--no-playlist")
        req.addOption("--no-warnings")
        req.addOption("--socket-timeout", "15")
        req.addOption("--extractor-retries", if (generic) "0" else "1")
        addCookies(ctx, req, url)
        // never wait for ever: stop yt-dlp after a while (an update may run first) so the older methods can try
        val pid = "vs_info_" + System.nanoTime()
        val wd = thread(isDaemon = true) {
            try {
                Thread.sleep(timeoutSec * 1000L)
                YoutubeDL.getInstance().destroyProcessById(pid)
            } catch (e: Exception) { }
        }
        val out = try {
            try {
                shared { YoutubeDL.getInstance().execute(req, pid).out }
            } catch (e: Throwable) {
                val m = e.message ?: ""
                val app = ctx.applicationContext
                if (isBroken(m) && repair(app)) {
                    // broken file replaced by the bundled one; then bring it up to date and try again
                    updateNow(app)
                    shared { YoutubeDL.getInstance().execute(req, "vs_info_retry_" + System.nanoTime()).out }
                } else if (!generic && !updatedThisRun && looksOutdated(m) && updateNow(app)) {
                    shared { YoutubeDL.getInstance().execute(req, "vs_info_retry_" + System.nanoTime()).out }
                } else if (!m.contains("Unsupported URL", true)) {
                    // one more try another way: IPv4 only, other YouTube players, a phone browser name
                    val alt = YoutubeDLRequest(url)
                    alt.addOption("--dump-single-json"); alt.addOption("--no-playlist"); alt.addOption("--no-warnings")
                    alt.addOption("--socket-timeout", "20"); alt.addOption("--force-ipv4")
                    alt.addOption("--extractor-retries", "2")
                    if (host.contains("youtu")) alt.addOption("--extractor-args", "youtube:player_client=default,mweb,android,ios")
                    else alt.addOption("--user-agent", "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36")
                    addCookies(ctx, alt, url)
                    try { shared { YoutubeDL.getInstance().execute(alt, "vs_info_alt_" + System.nanoTime()).out } } catch (x: Throwable) { throw e }
                } else throw e
            }
        } catch (e: Throwable) {
            lastError = shortError(e)
            throw e
        } finally {
            wd.interrupt()
        }
        val at = out.indexOf('{')
        if (at < 0) { lastError = "no data"; return null }
        val j = JSONObject(out.substring(at))

        val title = j.optString("title").ifBlank { j.optString("fulltitle") }.ifBlank { siteName(host) + " video" }
        val thumb = j.optString("thumbnail")
        val dur = j.optDouble("duration", -1.0)

        // best video format for each height; watermarked copies are skipped
        class C(val id: String, val h: Int, val size: Long, val hasAudio: Boolean, val avc: Boolean, val tbr: Double,
                val furl: String, val proto: String, val ext: String, val ref: String)
        val best = HashMap<Int, C>()
        val arr = j.optJSONArray("formats")
        if (arr != null) {
            for (i in 0 until arr.length()) {
                val f = arr.optJSONObject(i) ?: continue
                val id = f.optString("format_id")
                val note = f.optString("format_note").lowercase()
                if (id.isEmpty() || note.contains("watermark") || id.lowercase().contains("watermark")) continue
                val vc = f.optString("vcodec", "none")
                val h = f.optInt("height", 0)
                if (vc == "none" || vc.isEmpty() || h <= 0) continue
                val ac = f.optString("acodec", "none")
                val size = maxOf(f.optLong("filesize", 0L), f.optLong("filesize_approx", 0L))
                val c = C(id, h, size, ac != "none" && ac.isNotEmpty(), vc.startsWith("avc") || vc.startsWith("h264"), f.optDouble("tbr", 0.0),
                    f.optString("url"), f.optString("protocol"), f.optString("ext").lowercase(),
                    f.optJSONObject("http_headers")?.optString("Referer").orEmpty())
                val old = best[h]
                // prefer H.264 (plays everywhere), then the higher bitrate
                if (old == null || (c.avc && !old.avc) || (c.avc == old.avc && c.tbr > old.tbr)) best[h] = c
            }
        }
        val fmts = best.values.sortedByDescending { it.h }.take(6).map {
            val sel = if (it.hasAudio) it.id + "/b" else it.id + "+ba/" + it.id + "/b"
            // one plain H.264 MP4 with sound over http(s): can be fetched in many parts at once
            val plain = it.hasAudio && it.avc && it.ext == "mp4" && it.furl.startsWith("http") &&
                (it.proto == "https" || it.proto == "http")
            Fmt("${it.h}p", it.h, it.size, sel, if (plain) it.furl else "", if (plain) it.ref.ifBlank { url } else "")
        }
        val list = if (fmts.isNotEmpty()) fmts else listOf(Fmt("Original quality", 0, -1L, "b"))
        // who made it (only TikTok profiles are listed in the app)
        var handle = ""
        var who = ""
        var profileUrl = ""
        if (host.contains("tiktok")) {
            handle = tiktokHandle(j.optString("uploader_url"))
            if (handle.isEmpty()) handle = tiktokHandle(j.optString("webpage_url"))
            if (handle.isEmpty()) handle = tiktokHandle(url)
            if (handle.isEmpty()) handle = j.optString("uploader").takeIf { it.isNotBlank() && !it.all { c -> c.isDigit() } && !it.contains(' ') } ?: ""
            who = j.optString("channel").ifBlank { j.optString("creator") }.ifBlank { j.optString("uploader") }
            if (who.all { it.isDigit() }) who = ""
            if (handle.isNotEmpty()) profileUrl = "https://www.tiktok.com/@$handle"
        } else if (host.contains("instagram")) {
            val seg = Regex("instagram\\.com/([A-Za-z0-9._]+)").find(j.optString("uploader_url"))?.groupValues?.get(1) ?: ""
            handle = if (seg.isNotEmpty() && seg !in setOf("p", "reel", "reels", "tv", "stories", "explore")) seg
            else (j.optString("channel").ifBlank { j.optString("uploader_id") })
                .takeIf { it.isNotBlank() && !it.all { c -> c.isDigit() } && !it.contains(' ') } ?: ""
            who = j.optString("uploader").ifBlank { j.optString("channel") }
            if (who.all { it.isDigit() }) who = ""
            if (handle.isNotEmpty()) profileUrl = "https://www.instagram.com/$handle/"
        } else if (host.contains("facebook") || host.contains("fb.watch") || host.contains("fb.com")) {
            who = j.optString("uploader")
            if (who.all { it.isDigit() }) who = ""
            profileUrl = j.optString("uploader_url").ifBlank { j.optString("channel_url") }
            if (profileUrl.isBlank()) {
                val id = j.optString("uploader_id")
                if (id.isNotBlank() && id.all { it.isDigit() }) profileUrl = "https://www.facebook.com/$id"
            }
        }
        val track = j.optString("track").ifBlank { j.optString("alt_title") }.trim()
        val artist = j.optString("artist").ifBlank { j.optJSONArray("artists")?.optString(0).orEmpty() }.trim()
        val res = Info(siteName(host), title, thumb, dur, list, who, handle, profileUrl, track, artist)
        rememberInfo(url, res)
        return res
    }

    /**
     * The videos on a creator's profile page, newest first: items [from]..[to] (1 based). Background thread only.
     * Only the list is read (no video is opened), so it is quick. Throws when yt-dlp cannot read the profile.
     */
    fun profile(ctx: Context, profileUrl: String, handle: String, from: Int, to: Int): List<Entry> {
        lastError = ""
        try { ensure(ctx) } catch (e: Throwable) { lastError = shortError(e); throw e }
        fun request(): YoutubeDLRequest {
            val req = YoutubeDLRequest(profileUrl)
            req.addOption("--flat-playlist")
            req.addOption("--dump-single-json")
            req.addOption("--playlist-items", "$from:$to")
            req.addOption("--no-warnings")
            req.addOption("--socket-timeout", "15")
            req.addOption("--extractor-retries", "1")
            addCookies(ctx, req, profileUrl)
            return req
        }
        val pid = "vs_prof_" + System.nanoTime()
        val wd = thread(isDaemon = true) {
            try {
                Thread.sleep(75_000L)
                YoutubeDL.getInstance().destroyProcessById(pid)
            } catch (e: Exception) { }
        }
        val out = try {
            try {
                shared { YoutubeDL.getInstance().execute(request(), pid).out }
            } catch (e: Throwable) {
                val m = e.message ?: ""
                val app = ctx.applicationContext
                if (isBroken(m) && repair(app)) {
                    updateNow(app)
                    shared { YoutubeDL.getInstance().execute(request(), "vs_prof_retry_" + System.nanoTime()).out }
                } else if (!updatedThisRun && looksOutdated(m) && updateNow(app)) {
                    shared { YoutubeDL.getInstance().execute(request(), "vs_prof_retry_" + System.nanoTime()).out }
                } else throw e
            }
        } catch (e: Throwable) {
            lastError = shortError(e)
            throw e
        } finally {
            wd.interrupt()
        }
        val at = out.indexOf('{')
        if (at < 0) return emptyList()
        val arr = JSONObject(out.substring(at)).optJSONArray("entries") ?: return emptyList()
        val list = ArrayList<Entry>()
        for (i in 0 until arr.length()) {
            val e = arr.optJSONObject(i) ?: continue
            val id = e.optString("id")
            var link = e.optString("url").ifBlank { e.optString("webpage_url") }
            if (!link.startsWith("http")) {
                if (id.isEmpty()) continue
                link = if (profileUrl.contains("instagram.com")) "https://www.instagram.com/p/$id/"
                else "https://www.tiktok.com/@" + handle + "/video/" + id
            }
            var th = e.optString("thumbnail")
            if (th.isBlank()) {
                val ts = e.optJSONArray("thumbnails")
                if (ts != null && ts.length() > 0) th = ts.optJSONObject(ts.length() - 1)?.optString("url").orEmpty()
            }
            list.add(Entry(id.ifEmpty { link }, link, e.optString("title"), th, e.optLong("view_count", -1L), e.optDouble("duration", -1.0)))
        }
        return list
    }

    /**
     * Downloads into the cache and returns the finished file. The files keep their name between tries, so after a
     * network error yt-dlp continues from the part it already has.
     */
    fun download(
        ctx: Context, url: String, selector: String, audio: Boolean, base: String,
        cancelled: () -> Boolean, hold: () -> Unit, onProgress: (Int, String) -> Unit,
        recode: Boolean = false, audioFmt: String = "m4a"
    ): File {
        ensure(ctx)
        // first try with aria2c (16 connections per file = much faster on a slow / throttled link);
        // if that fails for any reason (not a cancel), run again with yt-dlp's own downloader
        val host = try { android.net.Uri.parse(url).host?.lowercase() ?: "" } catch (e: Exception) { "" }
        val sp = ctx.getSharedPreferences("vidro", Context.MODE_PRIVATE)
        val key = "ariafail_$host"
        // a site where aria2c failed twice in a row is not tried with it again (that run only wasted time);
        // one failure can be a dropped connection, so it is counted, not trusted
        if (ariaReady && !cancelled() && sp.getInt(key, 0) < 2) {
            try {
                val f = runDownload(ctx, url, selector, audio, base, cancelled, hold, onProgress, recode, true, audioFmt)
                if (host.isNotEmpty()) sp.edit().remove(key).apply()
                return f
            } catch (e: Exception) {
                if (cancelled()) throw e
                if (host.isNotEmpty()) sp.edit().putInt(key, sp.getInt(key, 0) + 1).apply()
            }
        }
        return runDownload(ctx, url, selector, audio, base, cancelled, hold, onProgress, recode, false, audioFmt)
    }

    private fun runDownload(
        ctx: Context, url: String, selector: String, audio: Boolean, base: String,
        cancelled: () -> Boolean, hold: () -> Unit, onProgress: (Int, String) -> Unit,
        recode: Boolean, aria: Boolean, audioFmt: String = "m4a"
    ): File {
        val dir = ctx.cacheDir
        val req = YoutubeDLRequest(url)
        req.addOption("-f", selector)
        req.addOption("--no-playlist")
        req.addOption("--newline")
        req.addOption("--no-warnings")
        req.addOption("--socket-timeout", "20")
        req.addOption("--retries", "10")
        req.addOption("--fragment-retries", "10")
        req.addOption("--concurrent-fragments", "16")
        req.addOption("--buffer-size", "256K")
        if (aria) {
            // plain files (Facebook / Instagram / TikTok mp4, separate video + sound) go through aria2c;
            // streams made of fragments (DASH / HLS) keep yt-dlp's own fast fragment downloader
            req.addOption("--downloader", "libaria2c.so")
            req.addOption("--downloader", "dash,m3u8:native")
            req.addOption("--external-downloader-args", "aria2c:-x 16 -s 16 -k 1M --file-allocation=none --summary-interval=1 --console-log-level=warn")
        }
        if (audio) {
            req.addOption("-x")
            req.addOption("--audio-format", audioFmt)
            if (audioFmt == "mp3") req.addOption("--audio-quality", "0")
        } else {
            req.addOption("--merge-output-format", "mp4")
            // last resort for a video this phone cannot show (for example AV1 / HEVC): convert it to H.264
            if (recode) req.addOption("--recode-video", "mp4")
        }
        req.addOption("-o", File(dir, "$base.%(ext)s").absolutePath)
        addCookies(ctx, req, url)

        val pid = "vs_$base"
        val speedRe = Regex("at\\s+([0-9.]+\\s?[KMG]?i?B/s)")
        val ariaSpeedRe = Regex("DL:([0-9.]+\\s?[KMG]?i?B)")
        val ariaPctRe = Regex("\\((\\d{1,3})%\\)")
        var lastPct = -1
        shared { YoutubeDL.getInstance().execute(req, pid) { p, _, line ->
            if (cancelled()) {
                try { YoutubeDL.getInstance().destroyProcessById(pid) } catch (e: Exception) { }
            } else {
                hold()
                var pct = p.toInt()
                var sp = speedRe.find(line)?.groupValues?.get(1) ?: ""
                if (aria && line.startsWith("[#")) {
                    // aria2c's own progress line: [#abc123 3.1MiB/20MiB(15%) CN:16 DL:2.4MiB ETA:7s]
                    ariaPctRe.find(line)?.groupValues?.get(1)?.toIntOrNull()?.let { pct = it.coerceAtMost(99) }
                    ariaSpeedRe.find(line)?.groupValues?.get(1)?.let { sp = "$it/s" }
                }
                if (pct >= 0 && (pct != lastPct || sp.isNotEmpty())) {
                    lastPct = pct
                    onProgress(pct, sp)
                }
            }
        } }
        val cands = dir.listFiles { x ->
            x.name.startsWith("$base.") && !x.name.endsWith(".part") && !x.name.endsWith(".ytdl") && !x.name.contains(".part-") &&
                !x.name.endsWith(".aria2")
        }?.toList() ?: emptyList()
        // a video download must give the video file, never a loose sound-only stream
        val vids = cands.filter { it.extension.lowercase() in setOf("mp4", "mkv", "webm", "mov") }
        val f = (if (!audio && vids.isNotEmpty()) vids else cands).maxByOrNull { it.length() }
        if (f == null || f.length() == 0L) throw Exception("Download failed")
        return f
    }

    /** True when the file has a picture this phone can really decode (not just a sound track). */
    fun hasPlayableVideo(f: File): Boolean {
        val r = android.media.MediaMetadataRetriever()
        return try {
            r.setDataSource(f.absolutePath)
            if (r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) != "yes") false
            else r.getFrameAtTime(0, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC) != null ||
                r.getFrameAtTime(1_000_000, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC) != null
        } catch (e: Throwable) {
            true   // cannot tell: leave the file as it is
        } finally {
            try { r.release() } catch (e: Throwable) { }
        }
    }

    /** A selector for the same height that prefers H.264, which every phone plays. */
    fun safeSelector(label: String): String {
        val h = label.filter { it.isDigit() }.toIntOrNull()
        val hf = if (h != null && h > 0) "[height<=$h]" else ""
        return "bv*$hf[vcodec^=avc]+ba/b$hf[vcodec^=avc]/bv*$hf+ba/b$hf/b"
    }

    fun cleanup(ctx: Context, base: String) {
        ctx.cacheDir.listFiles { x -> x.name.startsWith("$base.") }?.forEach { it.delete() }
    }
}
