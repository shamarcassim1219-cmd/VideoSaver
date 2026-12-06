package com.shamar.videosaver

import android.content.Context
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * The list of a creator's videos. First choice is tikwm (about one second, with the plain MP4 address of every
 * video, so they play at once); when that fails yt-dlp reads the profile page (slower, but it works on its own).
 */
object ProfileFeed {
    /** [next] = cursor for the following page (tikwm). [viaTikwm] tells which source gave this page. */
    class Page(val items: List<YtDlp.Entry>, val next: String, val more: Boolean, val viaTikwm: Boolean)

    private const val API = "https://www.tikwm.com"
    private fun abs(u: String) = if (u.startsWith("/")) API + u else u

    private fun get(url: String): String {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 20_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        return c.inputStream.bufferedReader().use { it.readText() }
    }

    /** One page of a creator's videos from tikwm. null = it did not work (the caller then uses yt-dlp). */
    fun tikwm(handle: String, cursor: String, count: Int): Page? {
        for (attempt in 0..1) {
            try {
                val j = JSONObject(get("$API/api/user/posts?unique_id=" + URLEncoder.encode(handle, "UTF-8") + "&count=$count&cursor=$cursor"))
                if (j.optInt("code", -1) != 0) {
                    // the free service allows one request per second: wait a moment and ask again
                    if (attempt == 0 && j.optString("msg").contains("limit", true)) { Thread.sleep(1300); continue }
                    return null
                }
                val d = j.optJSONObject("data") ?: return null
                val arr = d.optJSONArray("videos") ?: return null
                val list = ArrayList<YtDlp.Entry>()
                for (i in 0 until arr.length()) {
                    val v = arr.optJSONObject(i) ?: continue
                    val id = v.optString("video_id").ifEmpty { v.optString("id") }
                    if (id.isEmpty()) continue
                    val imgs = v.optJSONArray("images")
                    val photo = imgs != null && imgs.length() > 0
                    val play = if (photo) "" else abs(v.optString("play"))
                    val cover = abs(v.optString("cover").ifEmpty { v.optString("origin_cover") })
                    v.optJSONObject("author")?.let { TikTokAvatar.remember(handle, abs(it.optString("avatar"))) }
                    list.add(
                        YtDlp.Entry(
                            id, "https://www.tiktok.com/@$handle/video/$id", v.optString("title"), cover,
                            v.optLong("play_count", -1L), v.optDouble("duration", -1.0), play, photo
                        )
                    )
                }
                return Page(list, d.opt("cursor")?.toString() ?: "", d.optBoolean("hasMore", false), true)
            } catch (e: Exception) {
                return null
            }
        }
        return null
    }

    // ---- first page, read in the background as soon as the creator card is shown
    private val firstPages = ConcurrentHashMap<String, CompletableFuture<Page>>()

    private fun readFirst(app: Context, profileUrl: String, handle: String): Page {
        if (!profileUrl.contains("instagram.com")) tikwm(handle, "0", 20)?.let { if (it.items.isNotEmpty()) return it }
        val l = YtDlp.profile(app, profileUrl, handle, 1, YtDlp.FIRST_PAGE)
        return Page(l, "", l.size >= YtDlp.FIRST_PAGE, false)
    }

    fun prefetch(ctx: Context, profileUrl: String, handle: String) {
        val f = CompletableFuture<Page>()
        if (firstPages.putIfAbsent(profileUrl, f) != null) return
        val app = ctx.applicationContext
        thread(isDaemon = true) {
            try {
                val p = readFirst(app, profileUrl, handle)
                if (p.items.isEmpty()) firstPages.remove(profileUrl)
                f.complete(p)
            } catch (e: Throwable) {
                firstPages.remove(profileUrl)   // a failed read is tried again next time
                f.completeExceptionally(e)
            }
        }
    }

    /** The first page: from the background read when there is one (waits for it), otherwise read now. */
    fun firstPage(ctx: Context, profileUrl: String, handle: String): Page {
        prefetch(ctx, profileUrl, handle)
        val f = firstPages[profileUrl] ?: return readFirst(ctx.applicationContext, profileUrl, handle)
        try {
            return f.get(90, TimeUnit.SECONDS)
        } catch (e: ExecutionException) {
            throw e.cause ?: e
        }
    }
}
