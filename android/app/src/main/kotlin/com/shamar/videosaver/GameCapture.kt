package com.shamar.videosaver

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.Surface
import android.view.TextureView
import java.io.File
import java.io.InputStream

/** Asks Android's own question "record the screen?" over the game and goes away again. */
class GameAskActivity : Activity() {
    private val what get() = intent.getStringExtra("what") ?: "record"
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        if (b != null) return
        if (what == "record" && Build.VERSION.SDK_INT >= 29 && checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), 2)   // Android wants it for the sound of the game
        else ask()
    }
    override fun onRequestPermissionsResult(r: Int, p: Array<out String>, g: IntArray) = ask()
    private fun ask() {
        try {
            val m = getSystemService(MediaProjectionManager::class.java)
            @Suppress("DEPRECATION") startActivityForResult(if (Build.VERSION.SDK_INT >= 34) m.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay()) else m.createScreenCaptureIntent(), 1)
        } catch (_: Exception) { done(null) }
    }
    @Deprecated("") override fun onActivityResult(r: Int, code: Int, d: Intent?) { @Suppress("DEPRECATION") super.onActivityResult(r, code, d); done(if (code == RESULT_OK) d else null) }
    private fun done(d: Intent?) { finish(); overridePendingTransition(0, 0); GameService.me?.allowed(what, d) }
}

object GameFiles {
    /** Into the gallery: Movies/Zonara or Pictures/Zonara. Not on the main thread. */
    fun save(c: Context, from: InputStream, name: String, mime: String): Uri? {
        val movie = mime.startsWith("video/"); val dir = if (movie) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
        val to = if (movie) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val v = ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, name); put(MediaStore.MediaColumns.MIME_TYPE, mime) }
        if (Build.VERSION.SDK_INT >= 29) {
            v.put(MediaStore.MediaColumns.RELATIVE_PATH, "$dir/Zonara"); v.put(MediaStore.MediaColumns.IS_PENDING, 1)
            val u = c.contentResolver.insert(to, v) ?: return null
            val n = c.contentResolver.openOutputStream(u)!!.use { o -> from.use { it.copyTo(o) } }
            if (n < 500) { c.contentResolver.delete(u, null, null); return null }
            c.contentResolver.update(u, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            return u
        }
        @Suppress("DEPRECATION") val d = File(Environment.getExternalStoragePublicDirectory(dir), "Zonara").apply { mkdirs() }
        val f = File(d, name); f.outputStream().use { o -> from.use { it.copyTo(o) } }
        @Suppress("DEPRECATION") v.put(MediaStore.MediaColumns.DATA, f.absolutePath)
        return c.contentResolver.insert(to, v)
    }
}

/** Records the screen and the sound of the game into an MP4. */
class GameRecorder(private val c: Context, private val mp: MediaProjection, w0: Int, h0: Int, private val dpi: Int, quality: Int, private val ended: (File?) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val scale = (if (quality == 2) 1080f else if (quality == 1) 720f else 540f).let { s -> minOf(1f, s / minOf(w0, h0)) }
    private val w = (w0 * scale).toInt() / 16 * 16
    private val h = (h0 * scale).toInt() / 16 * 16
    private val file = File(c.cacheDir, "game-rec.mp4")
    private lateinit var video: MediaCodec
    private var audio: MediaCodec? = null
    private var mic: AudioRecord? = null
    private var show: VirtualDisplay? = null
    private lateinit var mux: MediaMuxer
    private val lock = Object()
    private var vt = -1; private var at = -1; private var muxing = false; private var left = 1
    @Volatile private var stop = false
    private var base = 0L
    var started = 0L; private set

    fun start(): Boolean = try {
        val f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, (w * h * 60 * .11).toInt().coerceIn(2_000_000, 16_000_000))
            setInteger(MediaFormat.KEY_FRAME_RATE, 60); setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000)
        }
        video = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        video.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val s = video.createInputSurface()
        video.start()
        mux = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        sound()
        base = System.nanoTime() / 1000
        started = System.currentTimeMillis()
        mp.registerCallback(object : MediaProjection.Callback() { override fun onStop() { finish() } }, main)
        show = mp.createVirtualDisplay("zonara-game", w, h, dpi, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, s, null, null)
        Thread({ drain(video, true) }, "game-video").start()
        audio?.let { a -> Thread({ feed(a) }, "game-sound").start(); Thread({ drain(a, false) }, "game-aac").start() }
        true
    } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "record", e); clean(); false }

    @SuppressLint("MissingPermission")
    private fun sound() {
        if (Build.VERSION.SDK_INT < 29 || c.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return
        try {
            val k = AudioPlaybackCaptureConfiguration.Builder(mp).addMatchingUsage(AudioAttributes.USAGE_GAME).addMatchingUsage(AudioAttributes.USAGE_MEDIA).addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build()
            val r = AudioRecord.Builder().setAudioPlaybackCaptureConfig(k).setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(44100).setChannelMask(AudioFormat.CHANNEL_IN_STEREO).build()).setBufferSizeInBytes(44100).build()
            if (r.state != AudioRecord.STATE_INITIALIZED) { r.release(); return }
            val a = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            a.configure(MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, 44100, 2).apply { setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC); setInteger(MediaFormat.KEY_BIT_RATE, 160_000); setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384) }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            a.start(); r.startRecording()
            mic = r; audio = a; left = 2
        } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "sound", e); mic = null; audio = null; left = 1 }
    }

    private fun feed(a: MediaCodec) {
        val b = ByteArray(8192); var sent = 0L
        try {
            val first = System.nanoTime() / 1000
            while (true) {
                val n = if (stop) 0 else mic!!.read(b, 0, b.size)
                val i = a.dequeueInputBuffer(500_000)
                if (i < 0) { if (stop) break; continue }
                val t = first + sent * 1_000_000 / (44100 * 4)
                if (n <= 0) { if (!stop) { a.queueInputBuffer(i, 0, 0, t, 0); Thread.sleep(10); continue }; a.queueInputBuffer(i, 0, 0, t, MediaCodec.BUFFER_FLAG_END_OF_STREAM); break }
                a.getInputBuffer(i)!!.apply { clear(); put(b, 0, n) }
                a.queueInputBuffer(i, 0, n, t, 0); sent += n
            }
        } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "feed", e) }
    }

    private fun drain(m: MediaCodec, v: Boolean) {
        val info = MediaCodec.BufferInfo(); var track = -1; var last = -1L; var quiet = 0
        try {
            while (true) {
                val i = m.dequeueOutputBuffer(info, 200_000)
                if (i == MediaCodec.INFO_TRY_AGAIN_LATER) { if (stop && ++quiet > 15) break; continue }
                if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    synchronized(lock) {
                        track = mux.addTrack(m.outputFormat); if (v) vt = track else at = track
                        if (vt >= 0 && (left == 1 || at >= 0)) { mux.start(); muxing = true; lock.notifyAll() }
                        val until = System.currentTimeMillis() + 4000
                        while (!muxing && !stop && System.currentTimeMillis() < until) lock.wait(200)
                    }
                    continue
                }
                if (i < 0) continue
                val t = info.presentationTimeUs - base
                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0 && t >= 0 && t > last) synchronized(lock) { if (muxing) { last = t; info.presentationTimeUs = t; mux.writeSampleData(track, m.getOutputBuffer(i)!!, info) } }
                m.releaseOutputBuffer(i, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "drain", e) }
        var over = false
        synchronized(lock) { left--; over = left == 0; lock.notifyAll() }
        if (over) { val ok = clean(); main.post { ended(if (ok && file.length() > 1000) file else null) } }
    }

    fun finish() {
        if (stop) return
        stop = true
        try { video.signalEndOfInputStream() } catch (_: Throwable) {}
        try { mic?.stop() } catch (_: Throwable) {}
    }

    private fun clean(): Boolean {
        var ok = false
        try { show?.release() } catch (_: Throwable) {}
        try { mic?.release() } catch (_: Throwable) {}
        try { video.stop(); video.release() } catch (_: Throwable) {}
        try { audio?.stop(); audio?.release() } catch (_: Throwable) {}
        try { if (muxing) { mux.stop(); ok = true }; mux.release() } catch (_: Throwable) { ok = false }
        try { mp.stop() } catch (_: Throwable) {}
        return ok
    }
}

/** Shows the middle of the screen enlarged in a small round window. */
@SuppressLint("ViewConstructor")
class GameLens(c: Context, private val mp: MediaProjection, private val w: Int, private val h: Int, private val dpi: Int, var zoom: Float, private val gone: () -> Unit) : TextureView(c), TextureView.SurfaceTextureListener {
    private var show: VirtualDisplay? = null
    private var s: Surface? = null
    init {
        surfaceTextureListener = this
        mp.registerCallback(object : MediaProjection.Callback() { override fun onStop() { gone() } }, Handler(Looper.getMainLooper()))
    }
    fun look() {
        val m = Matrix()
        // the picture of the whole screen is first stretched to this small window: back to its own shape, then larger
        m.setScale(w / width.toFloat() * zoom, h / height.toFloat() * zoom, width / 2f, height / 2f)
        setTransform(m)
    }
    override fun onSurfaceTextureAvailable(t: SurfaceTexture, a: Int, b: Int) {
        t.setDefaultBufferSize(w, h)
        s = Surface(t)
        try { show = mp.createVirtualDisplay("zonara-lens", w, h, dpi, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, s, null, null) } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "lens", e); gone() }
        look()
    }
    override fun onSurfaceTextureSizeChanged(t: SurfaceTexture, a: Int, b: Int) { t.setDefaultBufferSize(w, h); look() }
    override fun onSurfaceTextureDestroyed(t: SurfaceTexture): Boolean { end(); return true }
    override fun onSurfaceTextureUpdated(t: SurfaceTexture) {}
    fun end() { try { show?.release() } catch (_: Throwable) {}; show = null; try { s?.release() } catch (_: Throwable) {}; s = null; try { mp.stop() } catch (_: Throwable) {} }
}
