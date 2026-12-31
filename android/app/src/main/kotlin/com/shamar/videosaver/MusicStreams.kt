package com.shamar.videosaver

import okhttp3.Dns
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.exceptions.SignInConfirmNotBotException
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import java.io.IOException
import java.net.Inet4Address
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/** Finds the address of a song's sound. An address works for some hours, so it is kept that long. */
object MusicStreams {
    const val UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"

    /**
     * One line to YouTube for the question and the sound. It stays open between two songs, so a slow VPN has to say hello only once.
     * Many VPNs (V2Ray) carry only IPv4: the phone then waited for an IPv6 address that never answers. IPv4 is tried first, and because the
     * question and the sound go the same way, YouTube sees one address for both.
     */
    val net: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .dns(object : Dns {
                override fun lookup(hostname: String) = Dns.SYSTEM.lookup(hostname).sortedBy { if (it is Inet4Address) 0 else 1 }
            })
            // Mobile networks drop a quiet line without a word: the next song was asked for on the dead line and waited half a minute for
            // nothing, with the best signal. A line is now kept for a short time only, is asked for a sign of life, and is given up soon.
            .connectionPool(okhttp3.ConnectionPool(4, 20, TimeUnit.SECONDS)).pingInterval(5, TimeUnit.SECONDS)
            .connectTimeout(8, TimeUnit.SECONDS).readTimeout(12, TimeUnit.SECONDS).writeTimeout(12, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true).build()
    }

    /** For the first try of a piece of sound: a line that says nothing for this long is dead. */
    val brisk: OkHttpClient by lazy { net.newBuilder().connectTimeout(5, TimeUnit.SECONDS).readTimeout(4500, TimeUnit.MILLISECONDS).build() }
    private val quick: OkHttpClient by lazy { net.newBuilder().callTimeout(5, TimeUnit.SECONDS).build() }
    private val patient: OkHttpClient by lazy { net.newBuilder().callTimeout(20, TimeUnit.SECONDS).build() }

    /** New lines from now on. */
    fun fresh() { Thread { try { net.connectionPool.evictAll() } catch (_: Exception) {} }.start() }

    /** Another network (Wi-Fi, mobile data, a VPN): the old lines are dead, and the addresses belong to the old one. */
    fun moved() { kept.clear(); cutAt = 0L; fresh() }

    /** [hls]: the second way in the same answer of YouTube, the song as a list of small parts. */
    class Found(val url: String, val bytes: Long, val until: Long, val hls: String = "")

    /** The beginning of the song came, and then YouTube says no (403) to the rest of the file, also at a new address. Seen most with a VPN. */
    class Cut(why: String, by: Throwable) : IOException(why, by)
    fun cut(e: Throwable?) = chain(e).any { it is Cut }
    @Volatile private var cutAt = 0L
    fun wasCut(id: String) { faults[id] = "cut"; cutAt = System.currentTimeMillis() }
    /** It happened a short time ago on this network: the next songs take the second way from the start. */
    val narrow get() = System.currentTimeMillis() - cutAt < 2 * 3600_000L

    private val ATTR = Regex("([A-Z0-9-]+)=(\"[^\"]*\"|[^,]*)")
    private fun attrs(line: String) = ATTR.findAll(line.substringAfter(':')).associate { it.groupValues[1] to it.groupValues[2].trim('"') }
    fun ours(u: String) = try { android.net.Uri.parse(u).let { it.scheme == "https" && (it.host.orEmpty().endsWith(".googlevideo.com") || it.host.orEmpty().endsWith(".youtube.com")) } } catch (_: Exception) { false }

    /** Only the sound out of the list of all qualities, so that no picture is ever loaded. Without its own sound: the smallest one. */
    fun soundOf(master: String, low: Boolean): String? {
        val lines = master.lines().map { it.trim() }
        val all = lines.filter { it.startsWith("#EXT-X-MEDIA:") }.map { attrs(it) }.filter { it["TYPE"] == "AUDIO" && !it["URI"].isNullOrEmpty() }
        val own = all.filter { it["DEFAULT"] == "YES" }.ifEmpty { all }.sortedBy { it["GROUP-ID"]?.filter { c -> c.isDigit() }?.toIntOrNull() ?: 0 }
        if (own.isNotEmpty()) return (if (low) own.first() else own.last())["URI"]
        return lines.mapIndexedNotNull { i, l ->
            if (!l.startsWith("#EXT-X-STREAM-INF:")) null
            else lines.drop(i + 1).firstOrNull { it.isNotEmpty() && !it.startsWith("#") }?.let { (attrs(l)["BANDWIDTH"]?.toLongOrNull() ?: Long.MAX_VALUE) to it }
        }.minByOrNull { it.first }?.second
    }

    /** The address of the list of the song's parts. */
    fun parts(id: String, low: Boolean): String {
        val f = find(id, low)
        if (!ours(f.hls)) { faults[id] = "vpn"; throw Refused("no second way") }
        val (code, text) = net.newCall(okhttp3.Request.Builder().url(f.hls).header("User-Agent", UA).build()).execute().use { it.code to (it.body?.string() ?: "") }
        if (code !in 200..299) { forget(id); throw IOException("list $code") }
        val u = soundOf(text, low) ?: if (text.contains("#EXTINF")) f.hls else ""
        if (!ours(u)) { faults[id] = "vpn"; throw Refused("no sound in the list") }
        return u
    }

    /** YouTube does not give songs to this internet address (a VPN server that very many people use). */
    class Refused(why: String) : IOException(why)

    /** This song is not given to anybody here: asking again does not help. */
    class Never(why: String, by: Throwable? = null) : IOException(why, by)
    fun never(e: Throwable?) = chain(e).any { it is Never }

    private fun chain(e: Throwable?) = generateSequence(e) { it.cause }.take(12)
    fun refused(e: Throwable?) = chain(e).any { it is Refused }
    fun offline(e: Throwable?) = chain(e).any {
        it is java.net.UnknownHostException || it is java.net.SocketException || it is java.net.SocketTimeoutException || it is javax.net.ssl.SSLException ||
            it is java.io.InterruptedIOException || it is java.io.EOFException || it.javaClass.name.endsWith("StreamResetException") || it.javaClass.name.endsWith("ConnectionShutdownException")
    }

    private val kept = ConcurrentHashMap<String, Found>()
    /** Why the last try for a song failed: "vpn", "song" (not given to anybody here) or "". The player's own message loses that on its way to the pages. */
    private val faults = ConcurrentHashMap<String, String>()
    fun fault(id: String) = faults[id] ?: ""
    private val locks = ConcurrentHashMap<String, Any>()
    @Volatile private var ready = false

    @Synchronized private fun init() {
        if (ready) return
        NewPipe.init(Net, Localization("en", "GB"), ContentCountry("LK"))
        ready = true
    }

    fun forget(id: String) { if (id.isNotEmpty()) kept.keys.removeAll { it.startsWith(id) } }

    // "high" or "low", chosen in the settings of Zonara Music
    @Volatile var wifi = "high"
    @Volatile var mobile = "high"
    fun low(metered: Boolean) = (if (metered) mobile else wifi) == "low"

    /** Runs on the player's loading thread (never the main one). */
    @Throws(IOException::class)
    fun find(id: String, low: Boolean): Found {
        if (!Regex("[\\w-]{11}").matches(id)) throw IOException("bad id")
        val key = if (low) "$id-low" else id
        kept[key]?.let { if (it.until > System.currentTimeMillis()) return it }
        // the same song is asked for once, also when two loaders want it
        synchronized(locks.getOrPut(id) { Any() }) {
            kept[key]?.let { if (it.until > System.currentTimeMillis()) return it }
            try {
                val f = try { look(id, low) } catch (e: IOException) {
                    faults[id] = if (refused(e)) "vpn" else if (never(e)) "song" else ""
                    throw e
                }
                faults.remove(id)
                if (kept.size > 200) kept.clear()
                kept[key] = f
                return f
            } finally {
                locks.remove(id)
            }
        }
    }

    /** One short question first; when its answer is not understood, the long way of the library. */
    private fun look(id: String, low: Boolean): Found {
        try {
            return try { ask(id, low) } catch (e: Refused) { visitor = ""; ask(id, low) }
        } catch (e: Refused) {
            throw e
        } catch (e: IOException) {
            if (offline(e)) throw e
        } catch (e: Exception) {
            android.util.Log.w("ZaneMusic", "short way: ${e.javaClass.simpleName} ${e.message}")
        }
        try {
            init()
            val x = ServiceList.YouTube.getStreamExtractor("https://www.youtube.com/watch?v=$id")
            x.fetchPage()
            val all = x.audioStreams.filter { it.isUrl && it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
            val best = (if (low) all.minByOrNull { rate(it) } else all.maxByOrNull { rate(it) }) ?: throw Never("no sound")
            return found(best.content, 0L, try { x.hlsUrl ?: "" } catch (_: Exception) { "" })
        } catch (e: SignInConfirmNotBotException) {
            throw Refused(e.message ?: "refused")
        } catch (e: IOException) {
            throw e
        } catch (e: org.schabi.newpipe.extractor.exceptions.ExtractionException) {
            throw if (offline(e)) IOException(e) else Never(e.javaClass.simpleName + ": " + e.message, e)
        } catch (e: Throwable) {
            throw IOException(e.javaClass.simpleName + ": " + e.message, e)
        }
    }

    private fun found(url: String, bytes: Long, hls: String): Found {
        val q = android.net.Uri.parse(url)
        val ends = (q.getQueryParameter("expire")?.toLongOrNull() ?: 0L) * 1000
        return Found(url, if (bytes > 0) bytes else q.getQueryParameter("clen")?.toLongOrNull() ?: 0L,
            if (ends > 0) ends - 10 * 60_000 else System.currentTimeMillis() + 60 * 60_000, hls)
    }

    private fun rate(s: AudioStream) = if (s.averageBitrate > 0) s.averageBitrate else s.bitrate / 1000

    // ---- the short way: the same question NewPipeExtractor asks, without the three others around it ----
    private const val VERSION = "1.04"
    private const val MODEL = "RealityDevice17,1"
    private const val OS = "26.6.0.23O770"
    private const val APP = "com.google.visionos.youtube/$VERSION($MODEL; U; CPU visionOS 26_6_0 like Mac OS X; GB)"
    @Volatile private var visitor = ""
    @Volatile private var visitorAt = 0L
    private val JSON = "application/json".toMediaType()
    private const val ABC = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    private fun word(n: Int) = String(CharArray(n) { ABC[kotlin.random.Random.nextInt(ABC.length)] })

    private fun post(url: String, more: Map<String, Any>): JSONObject {
        val client = JSONObject().put("clientName", "VISIONOS").put("clientVersion", VERSION).put("clientScreen", "WATCH").put("platform", "MOBILE")
            .put("deviceMake", "Apple").put("deviceModel", MODEL).put("osName", "visionOS").put("osVersion", OS).put("hl", "en-GB").put("gl", "LK").put("utcOffsetMinutes", 0)
        if (visitor.isNotEmpty()) client.put("visitorData", visitor)
        val body = JSONObject().put("context", JSONObject().put("client", client)
            .put("request", JSONObject().put("internalExperimentFlags", org.json.JSONArray()).put("useSsl", true))
            .put("user", JSONObject().put("lockedSafetyMode", false)))
        for ((k, v) in more) body.put(k, v)
        val q = okhttp3.Request.Builder().url(url).header("User-Agent", APP).header("X-Goog-Api-Format-Version", "2").post(body.toString().toRequestBody(JSON)).build()
        val (code, text) = try { quick.newCall(q).execute().use { it.code to (it.body?.string() ?: "") } } catch (e: IOException) {
            if (Thread.currentThread().isInterrupted || e is java.net.UnknownHostException) throw e
            net.connectionPool.evictAll()   // a dead line: once more on a new one, with more time
            patient.newCall(q).execute().use { it.code to (it.body?.string() ?: "") }
        }
        if (code == 429 || code == 403) throw Refused("youtube $code")
        if (code !in 200..299) throw IOException("youtube $code")
        return JSONObject(text)
    }

    // ---- before anybody taps: the first song of a day waited for three questions one after the other, two or three seconds long ----
    private var prefs: android.content.SharedPreferences? = null
    private val warmer = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val asked = java.util.ArrayDeque<Long>()

    /** The music page is open: YouTube's hello is said, the lines are open, and the addresses of the songs somebody looks at are known. */
    fun warm(ctx: android.content.Context, ids: List<String>, low: Boolean) {
        val app = ctx.applicationContext
        warmer.execute {
            try {
                if (prefs == null) {
                    prefs = app.getSharedPreferences("zane_music", 0)
                    if (visitor.isEmpty()) { visitor = prefs?.getString("visitor", "") ?: ""; visitorAt = prefs?.getLong("visitorAt", 0L) ?: 0L }
                }
                hello()
                for (id in ids.take(3)) {
                    if (!Regex("[\\w-]{11}").matches(id) || id.startsWith("L_") || narrow) continue
                    if ((kept[if (low) "$id-low" else id]?.until ?: 0L) > System.currentTimeMillis()) continue
                    // never many questions: at most twenty in ten minutes
                    val t = System.currentTimeMillis()
                    while (asked.isNotEmpty() && t - asked.first() > 600_000L) asked.removeFirst()
                    if (asked.size >= 20) break
                    asked.addLast(t)
                    find(id, low)
                }
            } catch (_: Exception) {}
        }
    }

    private val helloLock = Any()
    private fun hello() = synchronized(helloLock) {
        if (visitor.isEmpty() || System.currentTimeMillis() - visitorAt > 4 * 3600_000L) {
            visitor = ""
            visitor = post("https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false", emptyMap()).optJSONObject("responseContext")?.optString("visitorData") ?: ""
            visitorAt = System.currentTimeMillis()
            prefs?.edit()?.putString("visitor", visitor)?.putLong("visitorAt", visitorAt)?.apply()
        }
    }

    private fun ask(id: String, low: Boolean): Found {
        hello()
        val j = post("https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false&t=${word(12)}&id=$id",
            mapOf("videoId" to id, "cpn" to word(16), "contentCheckOk" to true, "racyCheckOk" to true))
        val st = j.optJSONObject("playabilityStatus")
        if (st?.optString("status") != "OK") {
            val why = "${st?.optString("status")} ${st?.optString("reason")}"
            if (why.startsWith("LOGIN_REQUIRED") && why.contains("bot")) throw Refused(why)
            throw IllegalStateException(why)
        }
        if (j.optJSONObject("videoDetails")?.optString("videoId") != id) throw IllegalStateException("another song")
        val l = j.optJSONObject("streamingData")?.optJSONArray("adaptiveFormats") ?: throw IllegalStateException("no sound")
        val all = (0 until l.length()).mapNotNull { l.optJSONObject(it) }.filter {
            it.optString("mimeType").startsWith("audio/") && it.optString("url").startsWith("https://") && !it.optBoolean("isDrc") &&
                it.optJSONObject("audioTrack")?.optBoolean("audioIsDefault", true) != false
        }
        val best = (if (low) all.minByOrNull { rate(it) } else all.maxByOrNull { rate(it) }) ?: throw IllegalStateException("no sound")
        return found(best.getString("url"), best.optString("contentLength").toLongOrNull() ?: 0L, j.optJSONObject("streamingData")?.optString("hlsManifestUrl") ?: "")
    }

    /** The library's own numbers, so that both ways choose the same file: a half kept song is never finished with another one. */
    private fun rate(f: JSONObject) = when (f.optInt("itag")) { 139 -> 48; 249 -> 50; 250 -> 70; 140 -> 128; 171 -> 128; 251 -> 160; 141 -> 256; else -> f.optInt("bitrate") / 1000 }

    private object Net : Downloader() {
        override fun execute(request: Request): Response {
            val b = okhttp3.Request.Builder().url(request.url()).header("User-Agent", UA)
            for ((name, values) in request.headers()) {
                b.removeHeader(name)
                values.forEach { b.addHeader(name, it) }
            }
            b.method(request.httpMethod(), request.dataToSend()?.toRequestBody(null, 0))
            net.newCall(b.build()).execute().use { r ->
                if (r.code == 429) throw ReCaptchaException("too many requests", request.url())
                return Response(r.code, r.message, r.headers.toMultimap(), r.body?.string() ?: "", r.request.url.toString())
            }
        }
    }
}
