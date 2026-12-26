package com.shamar.videosaver

import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** The newest photos of the phone, small ones for the grid and one of them in full. Only read, never changed. */
object Gallery {
    private val pool = Executors.newFixedThreadPool(3)
    private const val MAX = 1600

    fun permissions(): Array<String> = when {
        Build.VERSION.SDK_INT >= 34 -> arrayOf("android.permission.READ_MEDIA_IMAGES", "android.permission.READ_MEDIA_VISUAL_USER_SELECTED")
        Build.VERSION.SDK_INT >= 33 -> arrayOf("android.permission.READ_MEDIA_IMAGES")
        else -> arrayOf("android.permission.READ_EXTERNAL_STORAGE")
    }

    fun allowed(c: Context) = permissions().any { c.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    fun run(a: Activity, result: MethodChannel.Result, work: () -> Any?) {
        pool.execute {
            val r = try { work() } catch (e: Throwable) { null }
            a.runOnUiThread { try { result.success(r) } catch (e: Exception) { } }
        }
    }

    private fun uri(id: String): Uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id.toLong())

    fun list(c: Context): List<String> {
        val out = ArrayList<String>()
        c.contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, arrayOf(MediaStore.Images.Media._ID), null, null, MediaStore.Images.Media.DATE_ADDED + " DESC")?.use {
            while (it.moveToNext() && out.size < 600) out.add(it.getLong(0).toString())
        }
        return out
    }

    private fun jpeg(b: Bitmap, q: Int): ByteArray = ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.JPEG, q, it) }.toByteArray()

    fun thumb(c: Context, id: String): ByteArray? {
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 29) c.contentResolver.loadThumbnail(uri(id), Size(320, 320), null)
        else MediaStore.Images.Thumbnails.getThumbnail(c.contentResolver, id.toLong(), MediaStore.Images.Thumbnails.MINI_KIND, null)
        return b?.let { jpeg(it, 80) }
    }

    /** A small picture of a photo or video that the app has saved. */
    fun small(c: Context, address: String, mime: String): ByteArray? {
        val u = Uri.parse(address)
        if (Build.VERSION.SDK_INT >= 29 && u.scheme == "content") {
            try { return jpeg(c.contentResolver.loadThumbnail(u, Size(240, 240), null), 80) } catch (e: Exception) { }
        }
        val b: Bitmap = if (mime.startsWith("video/")) {
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(c, u)
                r.getFrameAtTime(1_000_000) ?: r.getFrameAtTime(0)
            } finally { r.release() }
        } else {
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, o) }
            var s = 1
            while (minOf(o.outWidth, o.outHeight) / (s * 2) >= 240) s *= 2
            c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = s }) }
        } ?: return null
        val f = minOf(1f, 240f / minOf(b.width, b.height))
        return jpeg(Bitmap.createScaledBitmap(b, maxOf(1, (b.width * f).toInt()), maxOf(1, (b.height * f).toInt()), true), 80)
    }

    fun photo(c: Context, id: String): ByteArray? {
        val u = uri(id)
        if (Build.VERSION.SDK_INT >= 28) {
            val b = ImageDecoder.decodeBitmap(ImageDecoder.createSource(c.contentResolver, u)) { d, info, _ ->
                d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val w = info.size.width
                val h = info.size.height
                val f = MAX.toFloat() / maxOf(w, h)
                if (f < 1f) d.setTargetSize(maxOf(1, (w * f).toInt()), maxOf(1, (h * f).toInt()))
            }
            return jpeg(b, 88)
        }
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, o) }
        var s = 1
        while (maxOf(o.outWidth, o.outHeight) / (s * 2) >= MAX) s *= 2
        val b = c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = s }) } ?: return null
        val turn = c.contentResolver.openInputStream(u)?.use {
            when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) { 3 -> 180f; 6 -> 90f; 8 -> 270f; else -> 0f }
        } ?: 0f
        val f = minOf(1f, MAX.toFloat() / maxOf(b.width, b.height))
        return jpeg(Bitmap.createBitmap(b, 0, 0, b.width, b.height, Matrix().apply { postScale(f, f); postRotate(turn) }, true), 88)
    }
}
