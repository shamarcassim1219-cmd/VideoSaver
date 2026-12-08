package com.shamar.videosaver

import android.content.Context
import android.net.Uri

/** Folder name (inside Downloads/VideoSaver) for a page / video address, e.g. "YouTube", "Facebook". */
fun siteFolder(url: String?): String {
    val host = try { Uri.parse(url ?: "").host?.lowercase() ?: "" } catch (e: Exception) { "" }
    if (host.isEmpty()) return "Other"
    return when {
        host.contains("youtube") || host.contains("youtu.be") -> "YouTube"
        host.contains("facebook") || host.contains("fb.watch") || host.endsWith("fbcdn.net") -> "Facebook"
        host.contains("instagram") || host.contains("cdninstagram") -> "Instagram"
        host.contains("tiktok") -> "TikTok"
        host == "x.com" || host.endsWith(".x.com") || host.contains("twitter") || host.contains("twimg") -> "Twitter"
        else -> {
            val parts = host.split('.').filter { it.isNotEmpty() }
            val n = if (parts.size >= 2) parts[parts.size - 2] else parts[0]
            val clean = n.replace(Regex("[^a-z0-9_-]"), "")
            if (clean.isEmpty()) "Other" else clean.replaceFirstChar { it.uppercase() }
        }
    }
}

/**
 * A safe file name from a video title: removes characters a file name cannot have, drops any broken emoji
 * (a half surrogate pair), and cuts to [max] letters without splitting an emoji in two.
 */
fun safeFileName(title: String, max: Int = 80, fallback: String = "video"): String {
    val cleaned = title.replace(Regex("[\\\\/:*?\"<>|\\u0000-\\u001F]"), "_")
    val sb = StringBuilder(cleaned.length)
    var i = 0
    while (i < cleaned.length) {
        val c = cleaned[i]
        when {
            c.isHighSurrogate() && i + 1 < cleaned.length && cleaned[i + 1].isLowSurrogate() -> { sb.append(c); sb.append(cleaned[i + 1]); i += 2 }
            c.isHighSurrogate() || c.isLowSurrogate() -> i++   // a lone (broken) surrogate: drop it
            else -> { sb.append(c); i++ }
        }
    }
    var r = sb.toString().trim()
    if (r.length > max) {
        r = r.substring(0, max)
        if (r.isNotEmpty() && r.last().isHighSurrogate()) r = r.dropLast(1)
        r = r.trim()
    }
    return r.ifEmpty { fallback }
}

/** Remembers links already downloaded (any quality), so the person can be asked "download it again?" before
 *  the same video is fetched twice by mistake. Kept apart from [Pending]'s short "handled" list, which only
 *  stops the floating-button links from being offered again from the clipboard. */
object DlHistory {
    private fun sp(c: Context) = c.getSharedPreferences("dl_history", Context.MODE_PRIVATE)
    private fun norm(u: String): String {
        val x = try { Uri.parse(u) } catch (e: Exception) { null }
        return ((x?.host ?: "") + (x?.path ?: "")).trimEnd('/')
    }

    fun has(c: Context, u: String): Boolean {
        val n = norm(u)
        if (n.isEmpty()) return false
        return (sp(c).getString("urls", "") ?: "").split('\n').any { it == n }
    }

    fun add(c: Context, u: String) {
        val n = norm(u)
        if (n.isEmpty()) return
        val list = (sp(c).getString("urls", "") ?: "").split('\n').filter { it.isNotBlank() && it != n }.takeLast(400) + n
        sp(c).edit().putString("urls", list.joinToString("\n")).apply()
    }
}
