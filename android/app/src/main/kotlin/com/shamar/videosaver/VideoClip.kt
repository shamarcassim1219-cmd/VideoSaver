package com.shamar.videosaver

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.FrameDropEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Cuts a part out of a picked video and makes it small, on the phone's own video chip, so that only that part is sent.
 * One at a time: a new one stops the one before it. Everything here runs on the main thread (Transformer asks for that);
 * the heavy work is on its own threads. A null answer means "could not": the app then sends the video as it is.
 */
@OptIn(UnstableApi::class)
object VideoClip {
    private val main = Handler(Looper.getMainLooper())
    private var job: Transformer? = null
    private var answer: ((String?) -> Unit)? = null
    private var target: File? = null

    private fun finish(path: String?) {
        val a = answer
        if (path == null) target?.delete()
        job = null; answer = null; target = null
        a?.invoke(path)
    }

    fun cancel() {
        val j = job ?: return
        try { j.cancel() } catch (e: Exception) { }
        finish(null)
    }

    /** 0..100 */
    fun progress(): Int {
        val j = job ?: return 0
        val h = ProgressHolder()
        return if (j.getProgress(h) == Transformer.PROGRESS_STATE_AVAILABLE) h.progress else 0
    }

    /** Width and height as it is seen (a phone's upright video is stored lying down). */
    private fun size(path: String): Pair<Int, Int>? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
            val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
            val turned = (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0) % 180 != 0
            if (turned) Pair(h, w) else Pair(w, h)
        } catch (e: Exception) { null } finally { try { r.release() } catch (e: Exception) { } }
    }

    fun start(ctx: Context, path: String, startMs: Long, endMs: Long, side: Int, bitrate: Int, done: (String?) -> Unit) {
        cancel()
        // also what an older Android does not know (NoClassDefFoundError is not an Exception)
        try { run(ctx, path, startMs, endMs, side, bitrate, done) } catch (e: Throwable) {
            android.util.Log.w("ZaneClip", "clip did not start", e)
            if (answer != null) finish(null) else done(null)
        }
    }

    private fun run(ctx: Context, path: String, startMs: Long, endMs: Long, side: Int, bitrate: Int, done: (String?) -> Unit) {
        val wh = size(path) ?: return done(null)
        val long = maxOf(wh.first, wh.second)
        val height = if (long <= side) wh.second else Math.round(wh.second.toDouble() * side / long).toInt()
        val out = File(ctx.cacheDir, "clip-" + System.currentTimeMillis() + ".mp4")
        val part = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs.coerceAtLeast(0))
        if (endMs > startMs) part.setEndPositionMs(endMs)
        val effects = listOf<Effect>(FrameDropEffect.createDefaultFrameDropEffect(20f), Presentation.createForHeight(height / 2 * 2))
        val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(File(path))).setClippingConfiguration(part.build()).build())
            .setEffects(Effects(emptyList(), effects))
            .build()
        val t = Transformer.Builder(ctx)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setEncoderFactory(
                DefaultEncoderFactory.Builder(ctx)
                    .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(bitrate).build())
                    .setEnableFallback(true)
                    .build()
            )
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    if (target === out) finish(if (out.length() > 1000) out.absolutePath else null)
                }

                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    android.util.Log.w("ZaneClip", "clip failed: " + exportException.errorCodeName, exportException)
                    if (target === out) finish(null)
                }
            })
            .build()
        job = t; answer = done; target = out
        t.start(item, out.absolutePath)
    }

    /** Small pictures from all along the video, for the bar the two ends are moved on. */
    fun frames(path: String, count: Int, done: (List<ByteArray>) -> Unit) {
        Thread {
            val list = ArrayList<ByteArray>()
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(path)
                val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                val wh = size(path) ?: Pair(9, 16)
                val h = 120
                val w = (h * wh.first / maxOf(1, wh.second)).coerceIn(40, 240)
                for (i in 0 until count) {
                    val at = ms * 1000L * (2 * i + 1) / (2 * count)
                    val b: Bitmap = (if (Build.VERSION.SDK_INT >= 27) r.getScaledFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, w, h)
                    else r.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let { Bitmap.createScaledBitmap(it, w, h, true) }) ?: continue
                    val o = ByteArrayOutputStream()
                    b.compress(Bitmap.CompressFormat.JPEG, 70, o)
                    list.add(o.toByteArray())
                }
            } catch (e: Throwable) { } finally { try { r.release() } catch (e: Exception) { } }
            main.post { done(list) }
        }.start()
    }
}
