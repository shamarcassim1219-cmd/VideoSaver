package com.shamar.videosaver

import android.content.Context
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
    class Fmt(val label: String, val height: Int, val size: Long, val selector: String)

    class Info(
        val site: String,
        val title: String,
        val thumb: String,
        val duration: Double,
        val fmts: List<Fmt>
    )

    @Volatile private var ready = false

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

    @Synchronized private fun ensure(ctx: Context) {
        if (ready) return
        val app = ctx.applicationContext
        YoutubeDL.getInstance().init(app)
        try { FFmpeg.getInstance().init(app) } catch (e: Exception) { }
        ready = true
        // keep yt-dlp fresh in the background (Facebook / Instagram change often and old yt-dlp stops working)
        val sp = app.getSharedPreferences("ytdlp", Context.MODE_PRIVATE)
        if (System.currentTimeMillis() - sp.getLong("upd", 0L) > 12L * 3600 * 1000) {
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
        l.lock()
        try {
            YoutubeDL.getInstance().updateYoutubeDL(app)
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
        listOf("facebook.com", "fb.watch", "fb.com", "instagram.com", "tiktok.com")
            .any { host == it || host.endsWith(".$it") }

    private fun siteName(host: String): String = when {
        host.contains("tiktok") -> "TikTok"
        host.contains("instagram") -> "Instagram"
        else -> "Facebook"
    }

    /** Asks yt-dlp what the link holds. Background thread only. Returns null when yt-dlp could not read it. */
    fun info(ctx: Context, url: String, host: String): Info? {
        lastError = ""
        try { ensure(ctx) } catch (e: Throwable) { lastError = shortError(e); throw e }
        val req = YoutubeDLRequest(url)
        req.addOption("--dump-single-json")
        req.addOption("--no-playlist")
        req.addOption("--no-warnings")
        req.addOption("--socket-timeout", "20")
        req.addOption("--extractor-retries", "1")
        addCookies(ctx, req, url)
        // never wait for ever: stop yt-dlp after 2 minutes (an update may run first) so the older methods can try
        val pid = "vs_info_" + System.nanoTime()
        val wd = thread(isDaemon = true) {
            try {
                Thread.sleep(120000)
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
                } else if (!updatedThisRun && looksOutdated(m) && updateNow(app)) {
                    shared { YoutubeDL.getInstance().execute(req, "vs_info_retry_" + System.nanoTime()).out }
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
        class C(val id: String, val h: Int, val size: Long, val hasAudio: Boolean, val avc: Boolean, val tbr: Double)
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
                val c = C(id, h, size, ac != "none" && ac.isNotEmpty(), vc.startsWith("avc") || vc.startsWith("h264"), f.optDouble("tbr", 0.0))
                val old = best[h]
                // prefer H.264 (plays everywhere), then the higher bitrate
                if (old == null || (c.avc && !old.avc) || (c.avc == old.avc && c.tbr > old.tbr)) best[h] = c
            }
        }
        val fmts = best.values.sortedByDescending { it.h }.take(6).map {
            val sel = if (it.hasAudio) it.id + "/b" else it.id + "+ba/" + it.id + "/b"
            Fmt("${it.h}p", it.h, it.size, sel)
        }
        val list = if (fmts.isNotEmpty()) fmts else listOf(Fmt("Original quality", 0, -1L, "b"))
        return Info(siteName(host), title, thumb, dur, list)
    }

    /**
     * Downloads into the cache and returns the finished file. The files keep their name between tries, so after a
     * network error yt-dlp continues from the part it already has.
     */
    fun download(
        ctx: Context, url: String, selector: String, audio: Boolean, base: String,
        cancelled: () -> Boolean, hold: () -> Unit, onProgress: (Int, String) -> Unit,
        recode: Boolean = false
    ): File {
        ensure(ctx)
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
        if (audio) {
            req.addOption("-x")
            req.addOption("--audio-format", "m4a")
        } else {
            req.addOption("--merge-output-format", "mp4")
            // last resort for a video this phone cannot show (for example AV1 / HEVC): convert it to H.264
            if (recode) req.addOption("--recode-video", "mp4")
        }
        req.addOption("-o", File(dir, "$base.%(ext)s").absolutePath)
        addCookies(ctx, req, url)

        val pid = "vs_$base"
        val speedRe = Regex("at\\s+([0-9.]+\\s?[KMG]?i?B/s)")
        var lastPct = -1
        shared { YoutubeDL.getInstance().execute(req, pid) { p, _, line ->
            if (cancelled()) {
                try { YoutubeDL.getInstance().destroyProcessById(pid) } catch (e: Exception) { }
            } else {
                hold()
                val pct = p.toInt()
                val sp = speedRe.find(line)?.groupValues?.get(1) ?: ""
                if (pct >= 0 && pct != lastPct) {
                    lastPct = pct
                    onProgress(pct, sp)
                }
            }
        } }
        val cands = dir.listFiles { x ->
            x.name.startsWith("$base.") && !x.name.endsWith(".part") && !x.name.endsWith(".ytdl") && !x.name.contains(".part-")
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
