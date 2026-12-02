package com.shamar.videosaver

import android.content.Context
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import org.json.JSONObject
import java.io.File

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

    @Synchronized private fun ensure(ctx: Context) {
        if (ready) return
        val app = ctx.applicationContext
        YoutubeDL.getInstance().init(app)
        try { FFmpeg.getInstance().init(app) } catch (e: Exception) { }
        ready = true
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
        ensure(ctx)
        val req = YoutubeDLRequest(url)
        req.addOption("--dump-single-json")
        req.addOption("--no-playlist")
        req.addOption("--no-warnings")
        req.addOption("--socket-timeout", "20")
        val out = YoutubeDL.getInstance().execute(req).out
        val at = out.indexOf('{')
        if (at < 0) return null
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
        cancelled: () -> Boolean, hold: () -> Unit, onProgress: (Int, String) -> Unit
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
        req.addOption("--concurrent-fragments", "8")
        if (audio) {
            req.addOption("-x")
            req.addOption("--audio-format", "m4a")
        } else {
            req.addOption("--merge-output-format", "mp4")
        }
        req.addOption("-o", File(dir, "$base.%(ext)s").absolutePath)

        val pid = "vs_$base"
        val speedRe = Regex("at\\s+([0-9.]+\\s?[KMG]?i?B/s)")
        var lastPct = -1
        YoutubeDL.getInstance().execute(req, pid) { p, _, line ->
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
        }
        val f = dir.listFiles { x ->
            x.name.startsWith("$base.") && !x.name.endsWith(".part") && !x.name.endsWith(".ytdl") && !x.name.contains(".part-")
        }?.maxByOrNull { it.length() }
        if (f == null || f.length() == 0L) throw Exception("Download failed")
        return f
    }

    fun cleanup(ctx: Context, base: String) {
        ctx.cacheDir.listFiles { x -> x.name.startsWith("$base.") }?.forEach { it.delete() }
    }
}
