package com.shamar.videosaver

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/** The round profile picture of a TikTok creator. Shows the first letter until the real picture has loaded. */
object TikTokAvatar {
    private val urls = ConcurrentHashMap<String, String>()
    private val pics = ConcurrentHashMap<String, Bitmap>()

    /** A post page already told us the picture address: keep it (saves one page load). */
    fun remember(handle: String, url: String) {
        if (handle.isNotEmpty() && url.startsWith("http")) urls[handle] = url
    }

    /** Address of the picture, read from the creator's public TikTok page. "" when it cannot be found. */
    private fun urlFor(handle: String): String {
        urls[handle]?.let { return it }
        val u = try {
            val c = URL("https://www.tiktok.com/@$handle").openConnection() as HttpURLConnection
            c.connectTimeout = 10_000
            c.readTimeout = 15_000
            c.setRequestProperty("User-Agent", YouTube.UA)
            c.setRequestProperty("Accept-Language", "en-US,en;q=0.9")
            val html = c.inputStream.bufferedReader().use { it.readText() }
            val m = Regex("\"avatarLarger\":\"([^\"]+)\"").find(html)
                ?: Regex("\"avatarMedium\":\"([^\"]+)\"").find(html)
                ?: Regex("\"avatarThumb\":\"([^\"]+)\"").find(html)
            m?.groupValues?.get(1)?.replace("\\u002F", "/")?.replace("\\/", "/")?.replace("&amp;", "&") ?: ""
        } catch (e: Exception) { "" }
        if (u.startsWith("http")) urls[handle] = u
        return u
    }

    private fun download(url: String, size: Int): Bitmap? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        c.setRequestProperty("Referer", "https://www.tiktok.com/")
        val bytes = c.inputStream.use { it.readBytes() }
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
        var s = 1
        while (o.outWidth / (s * 2) >= size * 2) s *= 2
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = s })
    } catch (e: Exception) { null }

    /** A round avatar of [size] pixels. [letterSp] is the size of the fallback letter. */
    fun view(ctx: Context, name: String, handle: String, size: Int, letterSp: Float): View {
        val box = FrameLayout(ctx)
        box.background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(0xFF3D8062.toInt(), 0xFF1F5A44.toInt()))
            .apply { shape = GradientDrawable.OVAL }
        box.outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(v: View, o: Outline) { o.setOval(0, 0, v.width, v.height) }
        }
        box.clipToOutline = true
        box.addView(TextView(ctx).apply {
            text = (name.trimStart('@').firstOrNull() ?: 'T').uppercaseChar().toString()
            textSize = letterSp
            setTextColor(Color.WHITE)
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER
        }, FrameLayout.LayoutParams(-1, -1))
        val img = ImageView(ctx).apply { scaleType = ImageView.ScaleType.CENTER_CROP; alpha = 0f }
        box.addView(img, FrameLayout.LayoutParams(-1, -1))
        if (handle.isNotEmpty()) {
            pics[handle]?.let { img.setImageBitmap(it); img.alpha = 1f; return box }
            thread {
                val u = urlFor(handle)
                val b = if (u.isNotEmpty()) download(u, size) else null
                if (b != null) {
                    pics[handle] = b
                    Handler(Looper.getMainLooper()).post {
                        img.setImageBitmap(b)
                        img.animate().alpha(1f).setDuration(200).start()
                    }
                }
            }
        }
        return box
    }
}
