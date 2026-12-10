package com.shamar.videosaver

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.widget.ImageView
import org.json.JSONArray
import org.json.JSONObject
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.Executors

/** Music side of YouTube: songs, genres, search hints, recently played and the small picture loader the music screens share. */
object YtMusic {
    class Song(val url: String, val title: String, val artist: String, val secs: Int) {
        val id: String get() = try { Uri.parse(url).getQueryParameter("v").orEmpty() } catch (e: Exception) { "" }
        /** 16:9 picture; music uploads carry the square cover in the middle, so the loader crops the centre square. */
        val thumb: String get() = if (id.isEmpty()) "" else "https://i.ytimg.com/vi/$id/mqdefault.jpg"
    }

    class Genre(val name: String, val query: String, val color: Int, val emoji: String)

    val genres = listOf(
        Genre("Sinhala", "sinhala new songs", Color.parseColor("#E8115B"), "🎤"),
        Genre("Top hits", "top hits 2026", Color.parseColor("#1E3264"), "🔥"),
        Genre("Pop", "pop hits", Color.parseColor("#8D67AB"), "🎧"),
        Genre("Hip hop", "hip hop hits", Color.parseColor("#BC5900"), "🎙️"),
        Genre("Rock", "rock classics", Color.parseColor("#E13300"), "🎸"),
        Genre("Chill", "chill songs", Color.parseColor("#477D95"), "🌙"),
        Genre("Love songs", "romantic love songs", Color.parseColor("#DC148C"), "💘"),
        Genre("Tamil", "tamil hit songs", Color.parseColor("#148A08"), "🥁"),
        Genre("Hindi", "bollywood hit songs", Color.parseColor("#B49BC8"), "🎬"),
        Genre("Workout", "workout music", Color.parseColor("#503750"), "💪"),
        Genre("Party", "party songs", Color.parseColor("#AF2896"), "🪩"),
        Genre("Acoustic", "acoustic songs", Color.parseColor("#509BF5"), "🪕"),
        Genre("K-pop", "kpop hits", Color.parseColor("#0D73EC"), "✨"),
        Genre("Lofi", "lofi beats", Color.parseColor("#608108"), "☕")
    )

    fun fromItem(i: StreamInfoItem) = Song(i.url, i.name, cleanArtist(i.uploaderName), i.duration.toInt())

    private fun cleanArtist(a: String?) = (a ?: "").removeSuffix(" - Topic").removeSuffix("VEVO").trim()

    fun toTrack(s: Song, auto: Boolean = false) =
        MusicService.Track("", s.title, "audio/mp4", s.url, s.artist, s.thumb, s.secs, auto)

    /** Background thread only. Songs for a typed search or a genre. */
    fun search(q: String): List<Song> = YouTube.searchSongs(q)
        .filter { it.duration in 30..1200 || it.duration <= 0 }
        .map { fromItem(it) }
        .distinctBy { it.id }

    /** Background thread only. Google's search hints for what is being typed (empty when offline). */
    fun suggest(q: String): List<String> {
        if (q.isBlank()) return emptyList()
        return try {
            val c = URL("https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=" + URLEncoder.encode(q, "UTF-8"))
                .openConnection() as HttpURLConnection
            c.connectTimeout = 5_000; c.readTimeout = 8_000
            c.setRequestProperty("User-Agent", YouTube.UA)
            val arr = JSONArray(c.inputStream.bufferedReader().use { it.readText() }).getJSONArray(1)
            (0 until minOf(arr.length(), 8)).map { arr.getString(it) }
        } catch (e: Exception) { emptyList() }
    }

    // ---------------------------------------------------------------- recently played
    private fun prefs(c: Context) = c.getSharedPreferences("vidro", Context.MODE_PRIVATE)

    fun recents(c: Context): List<Song> = try {
        val a = JSONArray(prefs(c).getString("yt_recent", "[]"))
        (0 until a.length()).map { val o = a.getJSONObject(it); Song(o.getString("u"), o.optString("t"), o.optString("a"), o.optInt("s")) }
    } catch (e: Exception) { emptyList() }

    fun pushRecent(c: Context, s: Song) {
        try {
            val keep = recents(c).filter { it.url != s.url }
            val a = JSONArray()
            for (x in listOf(s) + keep.take(19)) a.put(JSONObject().put("u", x.url).put("t", x.title).put("a", x.artist).put("s", x.secs))
            prefs(c).edit().putString("yt_recent", a.toString()).apply()
        } catch (e: Exception) { }
    }

    // ---------------------------------------------------------------- colours
    /** A dark version of the picture's average colour: the background of the player and the mini player. */
    fun tone(b: Bitmap): Int = try {
        val p = Bitmap.createScaledBitmap(b, 1, 1, true).getPixel(0, 0)
        val hsv = FloatArray(3)
        Color.colorToHSV(p, hsv)
        hsv[1] = minOf(1f, hsv[1] * 1.1f)
        hsv[2] = minOf(hsv[2], 0.45f).coerceAtLeast(0.22f)
        Color.HSVToColor(hsv)
    } catch (e: Exception) { Color.parseColor("#2A2A2A") }

    fun time(secs: Int): String = "%d:%02d".format(secs / 60, secs % 60)

    // ---------------------------------------------------------------- pictures
    object Art {
        private val cache = android.util.LruCache<String, Bitmap>(80)
        private val pool = Executors.newFixedThreadPool(4)

        fun cached(url: String): Bitmap? = cache.get(url)

        /** The centre square of a picture. Background thread only. */
        fun fetchSquare(url: String, fallback: String? = null): Bitmap? {
            cache.get(url)?.let { return it }
            var b = YouTube.fetchBitmap(url)
            if (b == null && fallback != null) {
                cache.get(fallback)?.let { return it }
                b = YouTube.fetchBitmap(fallback)
                if (b != null) { val sq = square(b); cache.put(fallback, sq); return sq }
                return null
            }
            if (b == null) return null
            val sq = square(b)
            cache.put(url, sq)
            return sq
        }

        private fun square(b: Bitmap): Bitmap {
            val s = minOf(b.width, b.height)
            return if (b.width == b.height) b else Bitmap.createBitmap(b, (b.width - s) / 2, (b.height - s) / 2, s, s)
        }

        /** Puts the picture into [v] when it is ready (and only if [v] still wants it). */
        fun into(v: ImageView, url: String, big: Boolean = false, onDone: ((Bitmap) -> Unit)? = null) {
            v.tag = url
            if (url.isEmpty()) { v.setImageDrawable(null); return }
            val want = if (big) url.replace("mqdefault", "maxresdefault") else url
            val hit = cache.get(want) ?: if (big) cache.get(url) else null
            if (hit != null) { v.setImageBitmap(hit); onDone?.invoke(hit); return }
            v.setImageDrawable(null)
            pool.execute {
                val b = try { fetchSquare(want, if (big) url else null) } catch (e: Throwable) { null }
                if (b != null) v.post { if (v.tag == url) { v.setImageBitmap(b); onDone?.invoke(b) } }
            }
        }
    }
}
