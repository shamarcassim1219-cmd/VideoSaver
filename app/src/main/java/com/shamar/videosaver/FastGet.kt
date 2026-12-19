package com.shamar.videosaver

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/**
 * One plain file (for example a TikTok mp4) fetched in several ranged parts at once. Same bytes as one normal
 * download, so the quality is unchanged, but much faster on a slow or throttled link. When the server does not
 * accept ranges the file is read over one connection.
 */
object FastGet {
    private const val PARTS = 8
    private const val UA = "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"

    private fun open(url: String, headers: Map<String, String>, range: String?): HttpURLConnection {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 15_000
        c.readTimeout = 20_000
        c.instanceFollowRedirects = true
        c.setRequestProperty("User-Agent", headers["User-Agent"] ?: UA)
        for ((k, v) in headers) if (k != "User-Agent") c.setRequestProperty(k, v)
        if (range != null) c.setRequestProperty("Range", range)
        return c
    }

    /** Total size when the server accepts ranges, else -1. */
    private fun probe(url: String, headers: Map<String, String>): Long {
        val c = open(url, headers, "bytes=0-0")
        return try {
            if (c.responseCode == 206) c.getHeaderField("Content-Range")?.substringAfterLast("/")?.toLongOrNull() ?: -1L else -1L
        } catch (e: Exception) { -1L } finally { try { c.disconnect() } catch (e: Exception) { } }
    }

    private fun speedText(bps: Double): String =
        if (bps >= 1048576) String.format("%.1f MB/s", bps / 1048576.0) else String.format("%.0f KB/s", bps / 1024.0)

    /**
     * Downloads [url] into [dst]. [onProgress] gets (percent, speed text) about twice a second.
     * Throws DlCancelled when [cancelled] turns true, an IOException when the file could not be fetched.
     */
    fun download(
        url: String, headers: Map<String, String>, dst: File,
        cancelled: () -> Boolean, hold: () -> Unit, onProgress: (Int, String) -> Unit
    ) {
        val total = probe(url, headers)
        if (dst.exists()) dst.delete()
        if (total <= 0L) { single(url, headers, dst, cancelled, hold, onProgress); return }

        val chunk = if (total >= 16L * 1048576) 2L * 1048576 else maxOf(256L * 1024, total / PARTS)
        val count = ((total + chunk - 1) / chunk).toInt()
        val next = AtomicInteger(0)
        val got = AtomicLong(0)
        val failed = AtomicBoolean(false)
        var error: Throwable? = null
        val raf = RandomAccessFile(dst, "rw")
        raf.setLength(total)
        val ch = raf.channel
        try {
            val workers = (1..minOf(PARTS, count)).map {
                thread(isDaemon = true) {
                    try {
                        while (!failed.get() && !cancelled()) {
                            val idx = next.getAndIncrement()
                            if (idx >= count) break
                            val st = idx * chunk
                            val en = minOf(total - 1, st + chunk - 1)
                            var ok = false
                            var tries = 0
                            while (!ok && !failed.get() && !cancelled()) {
                                var counted = 0L
                                try {
                                    val c = open(url, headers, "bytes=$st-$en")
                                    try {
                                        if (c.responseCode != 206) throw IOException("range refused")
                                        c.inputStream.use { ins ->
                                            val buf = ByteArray(64 * 1024)
                                            var pos = st
                                            while (true) {
                                                hold()
                                                if (cancelled() || failed.get()) return@thread
                                                val n = ins.read(buf)
                                                if (n < 0) break
                                                ch.write(java.nio.ByteBuffer.wrap(buf, 0, n), pos)
                                                pos += n; counted += n
                                                got.addAndGet(n.toLong())
                                            }
                                            if (pos != en + 1) throw IOException("short part")
                                        }
                                    } finally { try { c.disconnect() } catch (e: Exception) { } }
                                    ok = true
                                } catch (e: Throwable) {
                                    got.addAndGet(-counted)        // this part starts again
                                    if (++tries >= 4) { error = e; failed.set(true) } else Thread.sleep(800L * tries)
                                }
                            }
                        }
                    } catch (e: Throwable) { error = e; failed.set(true) }
                }
            }
            var lastBytes = 0L
            var lastAt = System.currentTimeMillis()
            var ema = 0.0
            while (workers.any { it.isAlive }) {
                Thread.sleep(500)
                if (cancelled()) { failed.set(true); break }
                val now = System.currentTimeMillis()
                val b = got.get()
                val inst = (b - lastBytes) * 1000.0 / maxOf(1L, now - lastAt)
                ema = if (ema == 0.0) inst else ema * 0.6 + inst * 0.4
                lastBytes = b; lastAt = now
                onProgress(((b * 100) / total).toInt().coerceIn(0, 99), if (ema > 0) speedText(ema) else "")
            }
            workers.forEach { try { it.join(2000) } catch (e: Exception) { } }
        } finally {
            try { ch.close() } catch (e: Exception) { }
            try { raf.close() } catch (e: Exception) { }
        }
        if (cancelled()) { dst.delete(); throw DlCancelled() }
        if (failed.get() || got.get() < total) {
            // the ranged way failed: one normal connection is the last try
            try { dst.delete() } catch (e: Exception) { }
            val why = error
            try { single(url, headers, dst, cancelled, hold, onProgress); return } catch (e: DlCancelled) { throw e } catch (e: Throwable) {
                throw IOException(why?.message ?: e.message ?: "download failed")
            }
        }
        onProgress(99, "")
    }

    private fun single(
        url: String, headers: Map<String, String>, dst: File,
        cancelled: () -> Boolean, hold: () -> Unit, onProgress: (Int, String) -> Unit
    ) {
        val c = open(url, headers, null)
        try {
            if (c.responseCode !in 200..299) throw IOException("HTTP " + c.responseCode)
            val len = c.contentLengthLong
            var got = 0L
            var lastAt = System.currentTimeMillis()
            var lastBytes = 0L
            c.inputStream.use { ins ->
                dst.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        hold()
                        if (cancelled()) { dst.delete(); throw DlCancelled() }
                        val n = ins.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        got += n
                        val now = System.currentTimeMillis()
                        if (now - lastAt >= 500) {
                            val sp = (got - lastBytes) * 1000.0 / (now - lastAt)
                            lastAt = now; lastBytes = got
                            onProgress(if (len > 0) ((got * 100) / len).toInt().coerceIn(0, 99) else -1, speedText(sp))
                        }
                    }
                }
            }
            if (got == 0L) throw IOException("empty file")
        } finally { try { c.disconnect() } catch (e: Exception) { } }
    }
}
