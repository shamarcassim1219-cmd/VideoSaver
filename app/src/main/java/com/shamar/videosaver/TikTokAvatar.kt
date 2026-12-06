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

    private fun unesc(s: String) = s.replace("\\u002F", "/").replace("\\/", "/").replace("\\u0026", "&").replace("&amp;", "&")

    /** A TikTok video page (already loaded by the app) tells who made it and shows that creator's picture address. */
    fun learnFrom(html: String) {
        try {
            val t = unesc(html)
            val i = t.indexOf("\"author\":{")
            if (i < 0) return
            val w = t.substring(i, minOf(t.length, i + 2500))
            val h = Regex("\"uniqueId\":\"([^\"]+)\"").find(w)?.groupValues?.get(1) ?: return
            val a = (Regex("\"avatarLarger\":\"([^\"]+)\"").find(w) ?: Regex("\"avatarMedium\":\"([^\"]+)\"").find(w)
                ?: Regex("\"avatarThumb\":\"([^\"]+)\"").find(w))?.groupValues?.get(1) ?: return
            remember(h, a)
        } catch (e: Exception) { }
    }

    private fun fromTikwm(handle: String): String = try {
        val c = URL("https://www.tikwm.com/api/user/info?unique_id=" + java.net.URLEncoder.encode(handle, "UTF-8")).openConnection() as HttpURLConnection
        c.connectTimeout = 8_000
        c.readTimeout = 10_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        val u = org.json.JSONObject(c.inputStream.bufferedReader().use { it.readText() }).optJSONObject("data")?.optJSONObject("user")
        val a = u?.optString("avatarLarger").orEmpty().ifEmpty { u?.optString("avatarMedium").orEmpty() }.ifEmpty { u?.optString("avatarThumb").orEmpty() }
        if (a.startsWith("/")) "https://www.tikwm.com$a" else a
    } catch (e: Exception) { "" }

    private fun fromPage(handle: String): String = try {
        val c = URL("https://www.tiktok.com/@$handle").openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        c.setRequestProperty("Accept-Language", "en-US,en;q=0.9")
        val html = c.inputStream.bufferedReader().use { it.readText() }
        val t = unesc(html)
        (Regex("\"avatarLarger\":\"([^\"]+)\"").find(t) ?: Regex("\"avatarMedium\":\"([^\"]+)\"").find(t)
            ?: Regex("\"avatarThumb\":\"([^\"]+)\"").find(t))?.groupValues?.get(1) ?: ""
    } catch (e: Exception) { "" }

    private fun fromInstagram(user: String): String = try {
        val c = URL("https://i.instagram.com/api/v1/users/web_profile_info/?username=" + java.net.URLEncoder.encode(user, "UTF-8")).openConnection() as HttpURLConnection
        c.connectTimeout = 8_000
        c.readTimeout = 10_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        c.setRequestProperty("X-IG-App-ID", "936619743392459")
        android.webkit.CookieManager.getInstance().getCookie("https://www.instagram.com")?.let { c.setRequestProperty("Cookie", it) }
        val u = org.json.JSONObject(c.inputStream.bufferedReader().use { it.readText() }).optJSONObject("data")?.optJSONObject("user")
        u?.optString("profile_pic_url_hd").orEmpty().ifEmpty { u?.optString("profile_pic_url").orEmpty() }
    } catch (e: Exception) { "" }

    /** Address of the picture: already known, else tikwm, else the creator's public TikTok page. "" = not found.
     *  A key that starts with "ig:" is an Instagram name. */
    private fun urlFor(handle: String): String {
        urls[handle]?.let { return it }
        if (handle.startsWith("ig:")) {
            val i = fromInstagram(handle.removePrefix("ig:"))
            if (i.startsWith("http")) urls[handle] = i
            return if (i.startsWith("http")) i else ""
        }
        var u = fromTikwm(handle)
        if (!u.startsWith("http")) u = fromPage(handle)
        if (u.startsWith("http")) urls[handle] = u
        return if (u.startsWith("http")) u else ""
    }

    private fun download(url: String, size: Int): Bitmap? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        c.setRequestProperty("Referer", if (url.contains("instagram") || url.contains("fbcdn")) "https://www.instagram.com/" else "https://www.tiktok.com/")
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
