package com.shamar.videosaver

import android.webkit.CookieManager
import java.net.HttpURLConnection
import java.net.URL

/**
 * Pictures of a photo post (Facebook photo, Instagram picture / carousel...) for the background downloader,
 * which has no video to give yt-dlp. Uses the app browser's login when there is one. Background thread only.
 */
object PhotoGrab {
    private const val MOBILE = "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"
    private const val CRAWLER = "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)"

    private fun get(url: String, agent: String, cookies: Boolean): String? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 12_000; c.readTimeout = 20_000
        c.instanceFollowRedirects = true
        c.setRequestProperty("User-Agent", agent)
        c.setRequestProperty("Accept-Language", "en-US,en;q=0.9")
        if (cookies) CookieManager.getInstance().getCookie(url)?.let { c.setRequestProperty("Cookie", it) }
        if (c.responseCode in 200..299) c.inputStream.bufferedReader().use { it.readText() } else null
    } catch (e: Exception) { null }

    private fun decode(s: String) = s.replace("\\/", "/").replace("\\u0026", "&").replace("\\u002F", "/")
        .replace("&amp;", "&").replace("\\u0025", "%")

    private fun meta(html: String, prop: String): String? =
        (Regex("<meta[^>]+(?:property|name)=\"$prop\"[^>]+content=\"([^\"]*)\"", RegexOption.IGNORE_CASE).find(html)
            ?: Regex("<meta[^>]+content=\"([^\"]*)\"[^>]+(?:property|name)=\"$prop\"", RegexOption.IGNORE_CASE).find(html))
            ?.groupValues?.get(1)?.let { decode(it) }

    /** Picture links (largest copies first when the page has them), at most 20. */
    fun find(page: String): List<String> {
        val pages = listOfNotNull(get(page, MOBILE, true), get(page, CRAWLER, false))
        val seen = HashSet<String>()
        val out = ArrayList<String>()
        val junk = listOf("rsrc.php", "profile_pic", "/emoji", "avatar", "s150x150", "p50x50", "s64x64", "static.cdninstagram.com", "/safe_image.php")
        fun add(raw: String) {
            val u = decode(raw)
            if (!u.startsWith("http")) return
            val low = u.lowercase()
            if (junk.any { low.contains(it) }) return
            if (seen.add(u.substringBefore('?'))) out.add(u)
        }
        val pats = listOf(
            "\"viewer_image\"\\s*:\\s*\\{[^}]*?\"uri\"\\s*:\\s*\"(https?:[^\"]+)\"",         // Facebook photo viewer (full size)
            "\"photo_image\"\\s*:\\s*\\{[^}]*?\"uri\"\\s*:\\s*\"(https?:[^\"]+)\"",
            "\"display_url\"\\s*:\\s*\"(https?:[^\"]+)\"",                                    // Instagram
            "\"image_versions2\"\\s*:\\s*\\{\"candidates\"\\s*:\\s*\\[\\{[^}]*?\"url\"\\s*:\\s*\"(https?:[^\"]+)\"",
            "<img[^>]+class=\"EmbeddedMediaImage\"[^>]+src=\"(https?://[^\"]+)\""
        )
        for (h in pages) {
            for (p in pats) for (m in Regex(p, RegexOption.IGNORE_CASE).findAll(h)) { add(m.groupValues[1]); if (out.size >= 20) return out }
        }
        if (out.isEmpty()) for (h in pages) listOf("og:image", "twitter:image").mapNotNull { meta(h, it) }.forEach { add(it) }
        return out.take(20)
    }

    fun bytes(url: String): ByteArray? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 12_000; c.readTimeout = 30_000
        c.setRequestProperty("User-Agent", MOBILE)
        if (c.responseCode in 200..299) c.inputStream.use { it.readBytes() } else null
    } catch (e: Exception) { null }
}
