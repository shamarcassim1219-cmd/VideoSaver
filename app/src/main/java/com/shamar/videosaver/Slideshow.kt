package com.shamar.videosaver

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Paint
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer

/** A "photos + a song" post (TikTok photo mode...): no video file exists, only pictures and a music file. */
class Slide(
    val title: String,
    val images: List<String>,
    val music: String,
    val musicTitle: String,
    val referer: String,
    /** TikTok creator of the post: @handle (without @) and display name, "" when unknown. */
    val handle: String = "",
    val creator: String = ""
) {
    /** Total size of all the photos in bytes, -1 when the server does not tell. */
    @Volatile var bytes: Long = -1L
}

/** Counts the bytes written through it (shown as "1.2 / 4.2 MB" while photos download). */
class CountOut(private val o: java.io.OutputStream, private val total: java.util.concurrent.atomic.AtomicLong) : java.io.OutputStream() {
    var mine = 0L
    override fun write(b: Int) { o.write(b); mine++; total.incrementAndGet() }
    override fun write(b: ByteArray, off: Int, len: Int) { o.write(b, off, len); mine += len; total.addAndGet(len.toLong()) }
    override fun flush() = o.flush()
    override fun close() = o.close()
}

/** What was found inside a pasted page. */
class PageInfo(val title: String, val image: String, val video: String?, val slide: Slide?)

/** Result page content: one entry of the quality list. */
class PItem(val label: String, val run: () -> Unit)

class PGroup(val name: String, val items: List<PItem>)

class PResult(
    val title: String,
    val thumb: String,
    val pills: List<String>,
    val groups: List<PGroup>,
    val preview: Video? = null,
    /** TikTok creator of this post: profile link, @handle (without @) and display name. "" = unknown. */
    val profile: String = "",
    val handle: String = "",
    val creator: String = ""
)

/** Reads the TikTok page data (the "__UNIVERSAL_DATA_FOR_REHYDRATION__" json) and returns the photo post in it, if any. */
fun slideFromJson(json: String, referer: String): Slide? {
    try {
        val root = JSONObject(json)
        val scope = root.optJSONObject("__DEFAULT_SCOPE__") ?: return null
        val item = scope.optJSONObject("webapp.video-detail")
            ?.optJSONObject("itemInfo")?.optJSONObject("itemStruct") ?: return null
        val post = item.optJSONObject("imagePost") ?: return null
        val arr = post.optJSONArray("images") ?: return null
        val imgs = ArrayList<String>()
        for (i in 0 until arr.length()) {
            val list = arr.optJSONObject(i)?.optJSONObject("imageURL")?.optJSONArray("urlList") ?: continue
            var pick = ""
            for (k in 0 until list.length()) {
                val u = list.optString(k)
                if (!u.startsWith("http")) continue
                if (pick.isEmpty()) pick = u
                // phones cannot always open .heic pictures, so prefer a jpeg / webp address
                if (!u.substringBefore("?").lowercase().endsWith(".heic")) {
                    pick = u
                    break
                }
            }
            if (pick.isNotEmpty()) imgs.add(pick)
        }
        if (imgs.isEmpty()) return null
        val music = item.optJSONObject("music")
        val mu = music?.optString("playUrl") ?: ""
        val mt = music?.optString("title") ?: ""
        val desc = item.optString("desc")
        val title = desc.ifBlank { mt }.ifBlank { "TikTok photos" }
        val author = item.optJSONObject("author")
        val h = author?.optString("uniqueId").orEmpty()
        val nick = author?.optString("nickname").orEmpty()
        // the post already holds the creator's picture: remember it for the profile card
        TikTokAvatar.remember(h, author?.optString("avatarLarger").orEmpty().ifEmpty { author?.optString("avatarMedium").orEmpty() })
        return Slide(title, imgs, if (mu.startsWith("http")) mu else "", mt, referer, h, nick)
    } catch (e: Exception) {
        return null
    }
}

/** Builds an MP4 slideshow (H.264 video + AAC sound) from pictures and a song, using only Android's own codecs. */
object Slideshow {
    private const val FPS = 15
    private const val FADE = 5            // frames of cross fade between two pictures

    private fun durationUs(f: File): Long = try {
        val r = MediaMetadataRetriever()
        r.setDataSource(f.path)
        val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
        r.release()
        ms * 1000L
    } catch (e: Exception) {
        0L
    }

    /** Length of the first audio track, read from the track itself (used when the metadata reader gives nothing). */
    private fun trackDurationUs(f: File): Long = try {
        val ex = MediaExtractor()
        try {
            ex.setDataSource(f.path)
            var d = 0L
            for (i in 0 until ex.trackCount) {
                val fm = ex.getTrackFormat(i)
                if (fm.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true && fm.containsKey(MediaFormat.KEY_DURATION)) {
                    d = fm.getLong(MediaFormat.KEY_DURATION)
                    break
                }
            }
            d
        } finally { ex.release() }
    } catch (e: Exception) { 0L }

    /** Decodes a picture and scales it so it fits inside w x h (the rest stays black). */
    private fun load(f: File, w: Int, h: Int): Bitmap? {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        if (o.outWidth <= 0 || o.outHeight <= 0) return null
        var s = 1
        while (o.outWidth / (s * 2) >= w && o.outHeight / (s * 2) >= h) s *= 2
        val src = BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = s }) ?: return null
        val k = minOf(w.toFloat() / src.width, h.toFloat() / src.height)
        val nw = (src.width * k).toInt().coerceAtLeast(1)
        val nh = (src.height * k).toInt().coerceAtLeast(1)
        if (nw == src.width && nh == src.height) return src
        val out = Bitmap.createScaledBitmap(src, nw, nh, true)
        if (out !== src) src.recycle()
        return out
    }

    /** Returns an AAC file for the song (the song itself when it already is AAC), cut to [maxUs]. */
    private fun toAac(src: File, dst: File, maxUs: Long, check: () -> Unit): File {
        val ex = MediaExtractor()
        ex.setDataSource(src.path)
        var ti = -1
        var fmt: MediaFormat? = null
        for (i in 0 until ex.trackCount) {
            val f = ex.getTrackFormat(i)
            if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                ti = i
                fmt = f
                break
            }
        }
        if (ti < 0 || fmt == null) {
            ex.release()
            throw Exception("No audio track")
        }
        val mime = fmt.getString(MediaFormat.KEY_MIME)!!
        if (mime == "audio/mp4a-latm") {
            ex.release()
            return src
        }
        ex.selectTrack(ti)
        val sr = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val dec = MediaCodec.createDecoderByType(mime)
        val ef = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sr, ch).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, 128000)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 1 shl 16)
        }
        val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        val mux = MediaMuxer(dst.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var track = -1
        var started = false
        var decStarted = false
        var encStarted = false
        try {
            dec.configure(fmt, null, null, 0)
            dec.start()
            decStarted = true
            enc.configure(ef, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            enc.start()
            encStarted = true

            val ei = MediaCodec.BufferInfo()
            /** Moves finished AAC packets into the file. Returns true at the end of the stream. */
            fun drainEnc(waitUs: Long): Boolean {
                while (true) {
                    val i = enc.dequeueOutputBuffer(ei, waitUs)
                    if (i == MediaCodec.INFO_TRY_AGAIN_LATER) return false
                    if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        track = mux.addTrack(enc.outputFormat)
                        mux.start()
                        started = true
                    } else if (i >= 0) {
                        val b = enc.getOutputBuffer(i)!!
                        if (ei.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) ei.size = 0
                        if (ei.size > 0 && started) {
                            b.position(ei.offset)
                            b.limit(ei.offset + ei.size)
                            mux.writeSampleData(track, b, ei)
                        }
                        enc.releaseOutputBuffer(i, false)
                        if (ei.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
                    }
                }
            }

            var pcm = 0L
            val bpf = 2 * ch
            fun feed(chunk: ByteArray) {
                var off = 0
                while (off < chunk.size) {
                    val ii = enc.dequeueInputBuffer(5000)
                    if (ii < 0) {
                        drainEnc(0)
                        continue
                    }
                    val b = enc.getInputBuffer(ii)!!
                    b.clear()
                    val n = minOf(b.remaining(), chunk.size - off)
                    b.put(chunk, off, n)
                    enc.queueInputBuffer(ii, 0, n, pcm / bpf * 1_000_000L / sr, 0)
                    pcm += n
                    off += n
                }
                drainEnc(0)
            }

            val di = MediaCodec.BufferInfo()
            var inDone = false
            var decDone = false
            while (!decDone) {
                check()
                if (!inDone) {
                    val ii = dec.dequeueInputBuffer(5000)
                    if (ii >= 0) {
                        val b = dec.getInputBuffer(ii)!!
                        val n = ex.readSampleData(b, 0)
                        if (n < 0 || ex.sampleTime > maxUs) {
                            dec.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inDone = true
                        } else {
                            dec.queueInputBuffer(ii, 0, n, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val oi = dec.dequeueOutputBuffer(di, 5000)
                if (oi >= 0) {
                    val ob = dec.getOutputBuffer(oi)!!
                    if (di.size > 0) {
                        val chunk = ByteArray(di.size)
                        ob.position(di.offset)
                        ob.limit(di.offset + di.size)
                        ob.get(chunk)
                        feed(chunk)
                    }
                    dec.releaseOutputBuffer(oi, false)
                    if (di.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) decDone = true
                }
            }
            // tell the encoder that the song is over, then wait for its last packets
            while (true) {
                val ii = enc.dequeueInputBuffer(5000)
                if (ii >= 0) {
                    enc.queueInputBuffer(ii, 0, 0, pcm / bpf * 1_000_000L / sr, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    break
                }
                drainEnc(0)
            }
            var waits = 0
            while (waits < 600) {
                if (drainEnc(10000)) break
                waits++
            }
            if (!started) throw Exception("Could not read the song")
        } finally {
            try { if (decStarted) dec.stop() } catch (e: Exception) { }
            try { dec.release() } catch (e: Exception) { }
            try { if (encStarted) enc.stop() } catch (e: Exception) { }
            try { enc.release() } catch (e: Exception) { }
            try { if (started) mux.stop() } catch (e: Exception) { }
            try { mux.release() } catch (e: Exception) { }
            ex.release()
        }
        return dst
    }

    /**
     * Writes [out] (MP4). [photos] are shown one after another (about 3 seconds each, fading into each other),
     * [audio] is the song (optional). [onProgress] gets 0..100. [check] is called often (pause / cancel).
     */
    fun build(photos: List<File>, audio: File?, out: File, cacheDir: File, check: () -> Unit, onProgress: (Int) -> Unit) {
        if (photos.isEmpty()) throw Exception("No pictures")
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(photos[0].path, o)
        val landscape = o.outWidth > o.outHeight
        val w = if (landscape) 1280 else 720
        val h = if (landscape) 720 else 1280

        val n = photos.size
        var audioUs = if (audio != null) durationUs(audio) else 0L
        if (audio != null && audioUs <= 0L) audioUs = trackDurationUs(audio)
        if (audioUs > 600_000_000L) audioUs = 600_000_000L   // safety: never longer than 10 minutes
        // the video is as long as the whole song: every picture is shown for (song length / number of pictures),
        // so the song is never cut after a few seconds. Without a song: 3 seconds per picture.
        var per = 3.0
        if (audioUs > 0) per = maxOf(1.5, audioUs / 1e6 / n)
        val perFrames = (per * FPS).toInt().coerceAtLeast(FADE + 2)
        val totalUs = perFrames.toLong() * n * 1_000_000L / FPS

        // sound first (it needs to be an AAC file before it can go into the MP4)
        var aac: File? = null
        if (audio != null) {
            aac = try {
                toAac(audio, File(cacheDir, "ss_audio_${System.nanoTime()}.m4a"), totalUs, check)
            } catch (e: DlCancelled) {
                throw e
            } catch (e: Exception) {
                null   // no sound is better than no video
            }
        }

        val fmt = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, 3_000_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, FPS)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        var surface: android.view.Surface? = null
        var mux: MediaMuxer? = null
        var aEx: MediaExtractor? = null
        var encStarted = false
        var started = false
        try {
            enc.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = enc.createInputSurface()
            enc.start()
            encStarted = true
            val m = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            mux = m

            var aTrack = -1
            if (aac != null) {
                val x = MediaExtractor()
                x.setDataSource(aac.path)
                for (i in 0 until x.trackCount) {
                    if (x.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                        x.selectTrack(i)
                        aTrack = m.addTrack(x.getTrackFormat(i))
                        aEx = x
                        break
                    }
                }
                if (aTrack < 0) x.release()
            }

            var vTrack = -1
            var frames = 0L
            val info = MediaCodec.BufferInfo()
            /** Moves finished video packets into the file; the packet times are rewritten to a steady frame rate. */
            fun drain(end: Boolean) {
                var waits = 0
                while (true) {
                    val i = enc.dequeueOutputBuffer(info, if (end) 10000L else 0L)
                    if (i == MediaCodec.INFO_TRY_AGAIN_LATER) {
                        if (!end) return
                        waits++
                        if (waits > 600) return
                    } else if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        vTrack = m.addTrack(enc.outputFormat)
                        m.start()
                        started = true
                    } else if (i >= 0) {
                        waits = 0
                        val b = enc.getOutputBuffer(i)!!
                        if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                        if (info.size > 0 && started) {
                            info.presentationTimeUs = frames * 1_000_000L / FPS
                            frames++
                            b.position(info.offset)
                            b.limit(info.offset + info.size)
                            m.writeSampleData(vTrack, b, info)
                        }
                        enc.releaseOutputBuffer(i, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                    }
                }
            }

            val paint = Paint(Paint.FILTER_BITMAP_FLAG)
            var prev: Bitmap? = null
            var drawn = 0
            for (idx in 0 until n) {
                check()
                val bmp = load(photos[idx], w, h)
                if (bmp == null) {
                    onProgress((idx + 1) * 100 / n)
                    continue
                }
                drawn++
                val bx = ((w - bmp.width) / 2).toFloat()
                val by = ((h - bmp.height) / 2).toFloat()
                for (f in 0 until perFrames) {
                    if (f % 5 == 0) check()
                    val c = surface.lockCanvas(null)
                    try {
                        c.drawColor(Color.BLACK)
                        val p = prev
                        if (p != null && f < FADE) {
                            paint.alpha = 255
                            c.drawBitmap(p, ((w - p.width) / 2).toFloat(), ((h - p.height) / 2).toFloat(), paint)
                            paint.alpha = 255 * (f + 1) / (FADE + 1)
                            c.drawBitmap(bmp, bx, by, paint)
                        } else {
                            paint.alpha = 255
                            c.drawBitmap(bmp, bx, by, paint)
                        }
                    } finally {
                        surface.unlockCanvasAndPost(c)
                    }
                    drain(false)
                }
                prev?.recycle()
                prev = bmp
                onProgress((idx + 1) * 100 / n)
            }
            prev?.recycle()
            if (drawn == 0) throw Exception("Could not read the pictures")
            enc.signalEndOfInputStream()
            drain(true)
            if (!started) throw Exception("Video encoder did not start")

            // sound (only the part that fits the video)
            val x = aEx
            if (x != null && aTrack >= 0) {
                val buf = ByteBuffer.allocate(512 * 1024)
                val bi = MediaCodec.BufferInfo()
                while (true) {
                    check()
                    buf.clear()
                    val sz = x.readSampleData(buf, 0)
                    if (sz < 0) break
                    val t = x.sampleTime
                    if (t > totalUs + 500_000L) break
                    bi.set(0, sz, t,
                        if (x.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                    m.writeSampleData(aTrack, buf, bi)
                    x.advance()
                }
            }
        } finally {
            try { if (encStarted) enc.stop() } catch (e: Exception) { }
            try { enc.release() } catch (e: Exception) { }
            try { surface?.release() } catch (e: Exception) { }
            try { aEx?.release() } catch (e: Exception) { }
            try { if (started) mux?.stop() } catch (e: Exception) { }
            try { mux?.release() } catch (e: Exception) { }
            if (aac != null && aac !== audio) aac.delete()
        }
    }
}

/** Pulls the sound out of a video file into an .m4a file (no re-encoding). */
object AudioTools {
    fun extract(src: File, dst: File, check: () -> Unit) {
        val ex = MediaExtractor()
        var mux: MediaMuxer? = null
        var started = false
        try {
            ex.setDataSource(src.path)
            var ti = -1
            for (i in 0 until ex.trackCount) {
                if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    ti = i
                    break
                }
            }
            if (ti < 0) throw Exception("This video has no sound")
            val f = ex.getTrackFormat(ti)
            if (f.getString(MediaFormat.KEY_MIME) != "audio/mp4a-latm") throw Exception("Sound format not supported for audio only")
            ex.selectTrack(ti)
            val m = MediaMuxer(dst.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            mux = m
            val track = m.addTrack(f)
            m.start()
            started = true
            val buf = ByteBuffer.allocate(512 * 1024)
            val bi = MediaCodec.BufferInfo()
            var n = 0
            while (true) {
                if (n++ % 50 == 0) check()
                buf.clear()
                val sz = ex.readSampleData(buf, 0)
                if (sz < 0) break
                bi.set(0, sz, ex.sampleTime,
                    if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                m.writeSampleData(track, buf, bi)
                ex.advance()
            }
        } finally {
            try { if (started) mux?.stop() } catch (e: Exception) { }
            try { mux?.release() } catch (e: Exception) { }
            ex.release()
        }
    }
}
