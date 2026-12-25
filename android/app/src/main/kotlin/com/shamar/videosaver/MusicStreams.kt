package com.shamar.videosaver

import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap

/** Finds the address of a song's sound (NewPipeExtractor, GPL-3.0). An address works for some hours, so it is kept that long. */
object MusicStreams {
    const val UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"

    class Found(val url: String, val bytes: Long, val until: Long)

    private val kept = ConcurrentHashMap<String, Found>()
    private val locks = ConcurrentHashMap<String, Any>()
    @Volatile private var ready = false

    @Synchronized private fun init() {
        if (ready) return
        NewPipe.init(Net, Localization("en", "GB"), ContentCountry("LK"))
        ready = true
    }

    fun forget(id: String) { kept.keys.removeAll { it.startsWith(id) } }

    // "high" or "low", chosen in the settings of Zane Music
    @Volatile var wifi = "high"
    @Volatile var mobile = "high"
    @Volatile var metered = false

    /** Runs on the player's loading thread (never the main one). */
    @Throws(IOException::class)
    fun find(id: String): Found {
        if (!Regex("[\\w-]{11}").matches(id)) throw IOException("bad id")
        val low = (if (metered) mobile else wifi) == "low"
        val key = if (low) "$id-low" else id
        kept[key]?.let { if (it.until > System.currentTimeMillis()) return it }
        // the same song is asked for once, also when two loaders want it
        synchronized(locks.getOrPut(id) { Any() }) {
            kept[key]?.let { if (it.until > System.currentTimeMillis()) return it }
            try {
                init()
                val x = ServiceList.YouTube.getStreamExtractor("https://www.youtube.com/watch?v=$id")
                x.fetchPage()
                val all = x.audioStreams.filter { it.isUrl && it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
                val best = (if (low) all.minByOrNull { rate(it) } else all.maxByOrNull { rate(it) }) ?: throw IOException("no sound")
                val url = best.content
                val q = android.net.Uri.parse(url)
                val ends = (q.getQueryParameter("expire")?.toLongOrNull() ?: 0L) * 1000
                val f = Found(url, q.getQueryParameter("clen")?.toLongOrNull() ?: 0L,
                    if (ends > 0) ends - 10 * 60_000 else System.currentTimeMillis() + 60 * 60_000)
                if (kept.size > 200) kept.clear()
                kept[key] = f
                return f
            } catch (e: IOException) {
                throw e
            } catch (e: Throwable) {
                throw IOException(e.javaClass.simpleName + ": " + e.message, e)
            } finally {
                locks.remove(id)
            }
        }
    }

    private fun rate(s: AudioStream) = if (s.averageBitrate > 0) s.averageBitrate else s.bitrate / 1000

    private object Net : Downloader() {
        override fun execute(request: Request): Response {
            val c = URL(request.url()).openConnection() as HttpURLConnection
            try {
                c.connectTimeout = 12_000
                c.readTimeout = 15_000
                c.requestMethod = request.httpMethod()
                c.setRequestProperty("User-Agent", UA)
                for ((name, values) in request.headers()) {
                    values.forEachIndexed { i, v -> if (i == 0) c.setRequestProperty(name, v) else c.addRequestProperty(name, v) }
                }
                request.dataToSend()?.let { b ->
                    c.doOutput = true
                    c.setFixedLengthStreamingMode(b.size)
                    c.outputStream.use { it.write(b) }
                }
                val code = c.responseCode
                if (code == 429) throw ReCaptchaException("too many requests", request.url())
                val body = (if (code >= 400) c.errorStream else c.inputStream)?.use { it.readBytes().toString(Charsets.UTF_8) } ?: ""
                val heads = c.headerFields.filterKeys { it != null }
                return Response(code, c.responseMessage ?: "", heads, body, c.url.toString())
            } finally {
                c.disconnect()
            }
        }
    }
}
