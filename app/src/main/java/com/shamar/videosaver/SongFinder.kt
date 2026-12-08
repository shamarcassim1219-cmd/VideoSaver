package com.shamar.videosaver

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Finds the full song of a TikTok video: tikwm gives the name and singer of the sound the video uses,
 * then YouTube is searched for that song. Background thread only.
 */
object SongFinder {
    class Song(val name: String, val artist: String, val ytUrl: String, val ytTitle: String)

    /** null = no song name (an "original sound") or nothing found; [why] then says which */
    var why = ""

    /** A song name the site gave (yt-dlp "track" / "artist"): look for the full song on YouTube. */
    fun fromName(name: String, artist: String): Song? {
        why = ""
        if (name.isBlank()) { why = "This video does not say which song it uses."; return null }
        val hit = YouTube.searchFirst("$name $artist".trim(), name, artist)
        if (hit == null) { why = "The song \"$name\" was not found on YouTube."; return null }
        return Song(name, artist, hit.first, hit.second)
    }

    fun find(tiktokUrl: String): Song? {
        why = ""
        val c = URL("https://www.tikwm.com/api/?url=" + URLEncoder.encode(tiktokUrl, "UTF-8")).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 20_000
        c.setRequestProperty("User-Agent", YouTube.UA)
        val j = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
        val m = j.optJSONObject("data")?.optJSONObject("music_info")
        val name = m?.optString("title").orEmpty().trim()
        val artist = m?.optString("author").orEmpty().trim()
        val original = m?.optBoolean("original") == true || name.lowercase().startsWith("original sound") ||
            name.lowercase().startsWith("son original") || name.isEmpty()
        if (original) { why = "This video uses its own sound, not a known song."; return null }
        val hit = YouTube.searchFirst("$name $artist", name, artist)
        if (hit == null) { why = "The song \"$name\" was not found on YouTube."; return null }
        return Song(name, artist, hit.first, hit.second)
    }
}
