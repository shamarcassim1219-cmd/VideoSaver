package com.shamar.videosaver

import android.content.Context
import java.net.HttpURLConnection
import java.net.URL

/** Finds a playable address for one TikTok video, as fast as possible (used by the player on the profile page). */
object TikTokStream {
    class Stream(val url: String, val headers: Map<String, String>)

    private val pats = listOf(
        "\"playAddr\"\\s*:\\s*\"(https?://[^\"]+)\"",
        "\"PlayAddr\"\\s*:\\s*\\{[^}]*?\"UrlList\"\\s*:\\s*\\[\\s*\"(https?://[^\"]+)\""
    )

    /** Quick way (about one second): read the video page and take the play address that is written in it. */
    fun quick(pageUrl: String): Stream? = try {
        val c = URL(pageUrl).openConnection() as HttpURLConnection
        c.connectTimeout = 8_000
        c.readTimeout = 10_000
        c.instanceFollowRedirects = true
        c.setRequestProperty("User-Agent", YouTube.UA)
        c.setRequestProperty("Accept-Language", "en-US,en;q=0.9")
        val html = c.inputStream.bufferedReader().use { it.readText() }
        // the video address only plays together with the cookies this page sent
        val set = c.headerFields["Set-Cookie"] ?: c.headerFields["set-cookie"] ?: emptyList<String>()
        val cookie = set.joinToString("; ") { it.substringBefore(';') }
        val t = html.replace("\\/", "/").replace("\\u0026", "&").replace("\\u002F", "/").replace("&amp;", "&")
        var found = ""
        for (p in pats) {
            val m = Regex(p).find(t)
            if (m != null) { found = m.groupValues[1]; break }
        }
        if (found.isEmpty()) null else {
            val h = HashMap<String, String>()
            h["User-Agent"] = YouTube.UA
            h["Referer"] = "https://www.tiktok.com/"
            if (cookie.isNotEmpty()) h["Cookie"] = cookie
            Stream(found, h)
        }
    } catch (e: Exception) { null }

    /** Slower way (a few seconds): ask yt-dlp for the plain MP4 address. Used when the quick way fails. */
    fun viaYtDlp(ctx: Context, pageUrl: String): Stream? {
        val host = android.net.Uri.parse(pageUrl).host ?: "tiktok.com"
        val info = try { YtDlp.info(ctx, pageUrl, host) } catch (e: Throwable) { null } ?: return null
        val all = info.fmts.filter { it.direct.isNotEmpty() }
        val f = all.filter { it.height in 1..720 }.maxByOrNull { it.height } ?: all.firstOrNull() ?: return null
        return Stream(f.direct, mapOf("User-Agent" to YouTube.UA, "Referer" to f.referer.ifEmpty { "https://" + host + "/" }))
    }
}
