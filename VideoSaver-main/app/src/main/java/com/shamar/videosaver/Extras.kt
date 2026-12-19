package com.shamar.videosaver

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
