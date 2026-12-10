package com.shamar.videosaver

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaMuxer
import android.net.Uri
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.VideoStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer

/** One entry in the YouTube quality list. */
class YtOption(
    val label: String,
    val video: VideoStream?,   // null = audio only
    val audio: AudioStream?,   // null = video stream already has sound
    val ext: String,
    val mime: String
)

/** Minimal Downloader for NewPipeExtractor built on HttpURLConnection. */
private class YtHttp : Downloader() {
    override fun execute(request: Request): Response {
        val c = URL(request.url()).openConnection() as HttpURLConnection
        c.connectTimeout = 20000
        c.readTimeout = 30000
        c.requestMethod = request.httpMethod()
        c.setRequestProperty("User-Agent", YouTube.UA)
        for ((k, v) in request.headers()) {
            c.setRequestProperty(k, v.joinToString(", "))
        }
        val data = request.dataToSend()
        if (data != null) {
            c.doOutput = true
            c.outputStream.use { it.write(data) }
        }
        val code = c.responseCode
        if (code == 429) {
            c.disconnect()
            throw ReCaptchaException("YouTube asked for a captcha (too many requests)", request.url())
        }
        val stream = if (code >= 400) c.errorStream else c.inputStream
        val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
        val headers = HashMap<String, List<String>>()
        for ((k, v) in c.headerFields) if (k != null) headers[k] = v
        val last = c.url.toString()
        c.disconnect()
        return Response(code, c.responseMessage ?: "", headers, body, last)
    }
}

object YouTube {
    const val UA = "Mozilla/5.0 (Windows NT 10.0; rv:128.0) Gecko/20100101 Firefox/128.0"
    private const val CHUNK = 2L * 1024 * 1024   // smaller parts = more of them download at once
    private const val WORKERS = 12                    // YouTube limits the speed of every single connection
    private const val ANDROID_UA = "com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip"
    private const val IOS_UA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
    private val rn = java.util.concurrent.atomic.AtomicInteger(1)

    /**
     * googlevideo links that carry their size (clen) can be read the way the YouTube apps do it:
     * the part is asked for with a "range" url parameter and the user agent of the client that made the link.
     * Plain "Range" header requests are the ones YouTube slows down.
     */
    private fun paramCapable(url: String): Boolean {
        val u = Uri.parse(url)
        return (u.host ?: "").endsWith("googlevideo.com") && u.getQueryParameter("clen")?.toLongOrNull() != null
    }

    private fun clientUa(url: String): String = when (Uri.parse(url).getQueryParameter("c")) {
        "ANDROID" -> ANDROID_UA
        "IOS" -> IOS_UA
        else -> UA
    }

    /** Opens one part. param = true: url "range" parameter (status 200), false: Range header (status 206). */
    private fun openPart(url: String, start: Long, end: Long, param: Boolean): HttpURLConnection {
        val c: HttpURLConnection
        if (param) {
            val full = url.replace(Regex("&(range|rn)=[^&]*"), "") + "&range=$start-$end&rn=${rn.getAndIncrement()}"
            c = URL(full).openConnection() as HttpURLConnection
            c.setRequestProperty("User-Agent", clientUa(url))
        } else {
            c = URL(url).openConnection() as HttpURLConnection
            c.setRequestProperty("User-Agent", UA)
            c.setRequestProperty("Range", "bytes=$start-$end")
        }
        c.connectTimeout = 20000
        c.readTimeout = 30000
        return c
    }

    fun thumbUrl(watchUrl: String): String {
        val id = Uri.parse(watchUrl).getQueryParameter("v") ?: return ""
        return "https://i.ytimg.com/vi/$id/hqdefault.jpg"
    }

    fun fetchBitmap(url: String): android.graphics.Bitmap? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 10000
        c.readTimeout = 15000
        c.setRequestProperty("User-Agent", UA)
        c.inputStream.use { android.graphics.BitmapFactory.decodeStream(it) }
    } catch (e: Exception) {
        null
    }

    fun isYoutubePage(url: String?): Boolean {
        val h = try { Uri.parse(url ?: return false).host?.lowercase() } catch (e: Exception) { null } ?: return false
        return h == "youtube.com" || h.endsWith(".youtube.com")
    }

    /** Returns a clean watch URL if [url] is a YouTube video / short / youtu.be link, else null. */
    fun videoUrl(url: String?): String? {
        if (url.isNullOrEmpty()) return null
        val u = try { Uri.parse(url) } catch (e: Exception) { return null }
        val host = (u.host ?: return null).lowercase()
        val id: String? = when {
            host == "youtu.be" -> u.pathSegments.firstOrNull()
            host == "youtube.com" || host.endsWith(".youtube.com") -> {
                val seg = u.pathSegments
                when {
                    u.path == "/watch" -> u.getQueryParameter("v")
                    seg.size >= 2 && (seg[0] == "shorts" || seg[0] == "live" || seg[0] == "embed") -> seg[1]
                    else -> null
                }
            }
            else -> null
        }
        if (id.isNullOrEmpty()) return null
        return "https://www.youtube.com/watch?v=$id"
    }

    /** First YouTube video for a search (a song: 1 to 15 minutes long first). Returns (link, title) or null. */
    @Synchronized
    fun searchFirst(q: String, name: String = "", artist: String = ""): Pair<String, String>? {
        NewPipe.init(YtHttp())
        val ex = org.schabi.newpipe.extractor.ServiceList.YouTube.getSearchExtractor(q)
        ex.fetchPage()
        val items = ex.initialPage.items.filterIsInstance<org.schabi.newpipe.extractor.stream.StreamInfoItem>().take(12)
        if (items.isEmpty()) return null
        // the real song: its name (and singer) in the title, a song's length, the official upload first
        val n = name.lowercase().trim(); val a = artist.lowercase().trim()
        fun score(i: org.schabi.newpipe.extractor.stream.StreamInfoItem): Int {
            val t = (i.name + " " + (i.uploaderName ?: "")).lowercase()
            var sc = 0
            if (n.isNotEmpty() && t.contains(n)) sc += 4
            if (a.isNotEmpty() && t.contains(a.split(' ').first())) sc += 2
            if (i.duration in 90..600) sc += 2 else if (i.duration in 60..900) sc += 1
            if (t.contains("official")) sc += 1
            if (t.contains("lyric") || t.contains("cover") || t.contains("remix") || t.contains("slowed") || t.contains("sped up")) sc -= 1
            if (t.contains("#shorts") || i.duration in 1..59) sc -= 3
            return sc
        }
        val hit = items.maxByOrNull { score(it) } ?: return null
        return hit.url to hit.name
    }


    /** Songs for a search: YouTube Music's "songs" filter first, an ordinary search (no shorts, no hour-long mixes) as the fallback. */
    @Synchronized
    fun searchSongs(q: String): List<org.schabi.newpipe.extractor.stream.StreamInfoItem> {
        NewPipe.init(YtHttp())
        val yt = org.schabi.newpipe.extractor.ServiceList.YouTube
        var items: List<org.schabi.newpipe.extractor.stream.StreamInfoItem> = emptyList()
        try {
            val handler = yt.searchQHFactory.fromQuery(q, listOf("music_songs"), "")
            val ex = yt.getSearchExtractor(handler)
            ex.fetchPage()
            items = ex.initialPage.items.filterIsInstance<org.schabi.newpipe.extractor.stream.StreamInfoItem>()
        } catch (e: Exception) { }
        if (items.size < 4) {
            try {
                val ex = yt.getSearchExtractor(q)
                ex.fetchPage()
                val more = ex.initialPage.items.filterIsInstance<org.schabi.newpipe.extractor.stream.StreamInfoItem>()
                    .filter { it.duration in 61..900 }
                items = (items + more).distinctBy { it.url }
            } catch (e: Exception) { if (items.isEmpty()) throw e }
        }
        return items
    }

    /** Best sound-only stream that the phone's player can open (AAC / m4a first). */
    fun bestAudio(info: StreamInfo): AudioStream? {
        val a = info.audioStreams.filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
        return a.filter { it.format?.suffix == "m4a" }.maxByOrNull { it.averageBitrate }
            ?: a.maxByOrNull { it.averageBitrate }
    }

    /** Headers a googlevideo link wants when a player (not the downloader) opens it. */
    fun playHeaders(url: String): Map<String, String> = mapOf("User-Agent" to clientUa(url))

    @Synchronized
    fun load(watchUrl: String): StreamInfo {
        NewPipe.init(YtHttp())
        return StreamInfo.getInfo(watchUrl)
    }

    private fun height(r: String?): Int =
        Regex("(\\d+)p").find(r ?: "")?.groupValues?.get(1)?.toIntOrNull() ?: 0

    private fun fps(r: String?): Int =
        Regex("p(\\d+)").find(r ?: "")?.groupValues?.get(1)?.toIntOrNull() ?: 0

    /** Builds the list of choices, best quality first. */
    fun options(info: StreamInfo): List<YtOption> {
        val out = ArrayList<YtOption>()

        // best AAC audio (goes well into an mp4 container)
        val audios = info.audioStreams
            .filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
        val bestM4a = audios.filter { it.format?.suffix == "m4a" }.maxByOrNull { it.averageBitrate }

        // video-only (H.264 / mp4) + best m4a => muxed on the phone
        if (bestM4a != null) {
            val vo = info.videoOnlyStreams
                .filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
                .filter { it.format?.suffix == "mp4" }
                .filter { val c = it.codec; c == null || c.startsWith("avc") }
                .sortedWith(compareByDescending<VideoStream> { height(it.resolution) }
                    .thenByDescending { fps(it.resolution) })
            val seen = HashSet<String>()
            for (v in vo) {
                val res = v.resolution ?: continue
                if (!seen.add(res)) continue
                out.add(YtOption("$res • MP4 (video + audio)", v, bestM4a, "mp4", "video/mp4"))
            }
        }

        // ready-made streams that already contain sound (usually 360p / 720p)
        info.videoStreams
            .filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
            .sortedByDescending { height(it.resolution) }
            .forEach { v ->
                val ext = v.format?.suffix ?: "mp4"
                out.add(YtOption("${v.resolution} • ${ext.uppercase()} (single file)", v, null, ext, "video/$ext"))
            }

        out.sortWith(compareByDescending<YtOption> { height(it.video?.resolution) }
            .thenByDescending { fps(it.video?.resolution) })

        // audio only: every distinct format / bitrate, best first
        val seen = HashSet<String>()
        for (a in audios.sortedByDescending { it.averageBitrate }) {
            val ext = a.format?.suffix ?: "m4a"
            if (!seen.add(ext + a.averageBitrate) || seen.size > 5) continue
            val mime = if (ext == "m4a") "audio/mp4" else "audio/$ext"
            out.add(YtOption("Audio only • ${ext.uppercase()} • ${a.averageBitrate} kbps", null, a, ext, mime))
        }
        return out
    }

    /** Downloads [url] into [file] using ranged requests (YouTube throttles / blocks one huge request). */
    fun fetchTo(url: String, file: File, onProgress: (done: Long, total: Long) -> Unit) {
        // 1) the fast way (url range parameter), 2) ranged parts with a Range header, 3) one part after another
        val ways = if (paramCapable(url)) listOf(true, false) else listOf(false)
        for (param in ways) {
            try {
                fetchParallel(url, file, onProgress, param)
                return
            } catch (e: Exception) {
            }
        }
        fetchSeq(url, file, onProgress)
    }

    private fun chunkAt(url: String, ch: java.nio.channels.FileChannel, start: Long, end: Long,
                        done: java.util.concurrent.atomic.AtomicLong, total: Long,
                        onProgress: (Long, Long) -> Unit, param: Boolean) {
        var attempt = 0
        while (true) {
            var mine = 0L
            val c = openPart(url, start, end, param)
            try {
                val code = c.responseCode
                if (code != 206 && !(param && code == 200)) throw Exception("HTTP $code")
                c.inputStream.use { inp ->
                    val buf = ByteArray(256 * 1024)
                    var n = inp.read(buf)
                    while (n >= 0) {
                        writeFully(ch, buf, n, start + mine)
                        mine += n
                        onProgress(done.addAndGet(n.toLong()), total)
                        n = inp.read(buf)
                    }
                }
                if (mine != end - start + 1) throw Exception("Incomplete part")
                return
            } catch (e: Exception) {
                done.addAndGet(-mine)
                if (++attempt >= 3) throw e
                Thread.sleep(400)
            } finally {
                c.disconnect()
            }
        }
    }

    /** Several ranged parts at once; throws when the server does not allow it (caller falls back). */
    private fun fetchParallel(url: String, file: File, onProgress: (done: Long, total: Long) -> Unit,
                              param: Boolean) {
        val total: Long = if (param) {
            Uri.parse(url).getQueryParameter("clen")?.toLongOrNull() ?: throw Exception("Unknown file size")
        } else {
            val c0 = openPart(url, 0, 0, false)
            try {
                if (c0.responseCode != 206) throw Exception("No range support")
                c0.getHeaderField("Content-Range")?.substringAfterLast('/')?.toLongOrNull()
                    ?: throw Exception("Unknown file size")
            } finally {
                c0.disconnect()
            }
        }
        if (total < 2 * CHUNK) throw Exception("Small file")
        val chunks = ((total + CHUNK - 1) / CHUNK).toInt()
        val next = java.util.concurrent.atomic.AtomicInteger(0)
        val done = java.util.concurrent.atomic.AtomicLong(0)
        val fail = java.util.concurrent.atomic.AtomicReference<Throwable?>(null)
        java.io.RandomAccessFile(file, "rw").use { raf ->
            raf.setLength(total)
            val ch = raf.channel
            val workers = (1..WORKERS).map {
                kotlin.concurrent.thread {
                    try {
                        while (fail.get() == null) {
                            val i = next.getAndIncrement()
                            if (i >= chunks) break
                            val st = i * CHUNK
                            chunkAt(url, ch, st, minOf(total, st + CHUNK) - 1, done, total, onProgress, param)
                        }
                    } catch (e: Throwable) {
                        fail.compareAndSet(null, e)
                    }
                }
            }
            workers.forEach { it.join() }
        }
        fail.get()?.let { throw Exception(it.message ?: "Download failed") }
    }

    private fun fetchSeq(url: String, file: File, onProgress: (done: Long, total: Long) -> Unit) {
        var pos = 0L
        var total = -1L
        file.outputStream().use { out ->
            val buf = ByteArray(256 * 1024)
            while (total < 0 || pos < total) {
                val c = URL(url).openConnection() as HttpURLConnection
                c.connectTimeout = 20000
                c.readTimeout = 30000
                c.setRequestProperty("User-Agent", UA)
                c.setRequestProperty("Range", "bytes=$pos-${pos + CHUNK - 1}")
                val code = c.responseCode
                try {
                    if (code == 200) {
                        // server ignored Range: take everything it sends
                        total = c.contentLengthLong
                        c.inputStream.use { inp ->
                            var n = inp.read(buf)
                            while (n >= 0) {
                                out.write(buf, 0, n)
                                pos += n
                                onProgress(pos, total)
                                n = inp.read(buf)
                            }
                        }
                        total = pos
                        break
                    }
                    if (code != 206) throw Exception("HTTP $code")
                    if (total < 0) {
                        total = c.getHeaderField("Content-Range")
                            ?.substringAfterLast('/')?.toLongOrNull()
                            ?: throw Exception("Unknown file size")
                    }
                    var got = 0L
                    c.inputStream.use { inp ->
                        var n = inp.read(buf)
                        while (n >= 0) {
                            out.write(buf, 0, n)
                            got += n
                            pos += n
                            onProgress(pos, total)
                            n = inp.read(buf)
                        }
                    }
                    if (got == 0L) throw Exception("Empty response")
                } finally {
                    c.disconnect()
                }
            }
        }
    }

    private fun pickTrack(ex: MediaExtractor, prefix: String): Int {
        for (i in 0 until ex.trackCount) {
            val m = ex.getTrackFormat(i).getString(android.media.MediaFormat.KEY_MIME) ?: continue
            if (m.startsWith(prefix)) return i
        }
        throw Exception("No $prefix track found")
    }

    private fun copyTrack(ex: MediaExtractor, mm: MediaMuxer, idx: Int) {
        val buf = ByteBuffer.allocate(8 * 1024 * 1024)
        val info = MediaCodec.BufferInfo()
        while (true) {
            buf.clear()
            val n = ex.readSampleData(buf, 0)
            if (n < 0) break
            val flags = if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0)
                MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
            info.set(0, n, ex.sampleTime, flags)
            mm.writeSampleData(idx, buf, info)
            ex.advance()
        }
    }

    /** Joins a video-only file and an audio-only file into one mp4. */
    fun mux(video: File, audio: File, out: File) {
        val ve = MediaExtractor()
        val ae = MediaExtractor()
        var mm: MediaMuxer? = null
        try {
            ve.setDataSource(video.absolutePath)
            ae.setDataSource(audio.absolutePath)
            val vt = pickTrack(ve, "video/")
            val at = pickTrack(ae, "audio/")
            ve.selectTrack(vt)
            ae.selectTrack(at)
            mm = MediaMuxer(out.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val vi = mm.addTrack(ve.getTrackFormat(vt))
            val ai = mm.addTrack(ae.getTrackFormat(at))
            mm.start()
            copyTrack(ve, mm, vi)
            copyTrack(ae, mm, ai)
            mm.stop()
        } finally {
            try { mm?.release() } catch (e: Exception) { }
            ve.release()
            ae.release()
        }
    }
}
