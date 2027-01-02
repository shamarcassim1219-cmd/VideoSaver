package com.shamar.videosaver

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.core.content.ContextCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.CacheWriter
import androidx.media3.datasource.cache.ContentMetadata
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

private const val SONG = "zane://song/"
private const val LOW = "-low"
private const val PARTS = "zane://hls/"   // the second way to the same song, see MusicLine

/** Plays Zane Music, also with the screen off. Android shows the buttons in the notification and on the lock screen by itself. */
@OptIn(UnstableApi::class)
class MusicService : MediaSessionService() {
    private var session: MediaSession? = null
    private lateinit var player: ExoPlayer
    private lateinit var tail: ExoPlayer        // the end of the song before, while the next one already starts
    private val tailFx = FxProcessor()
    private val main = Handler(Looper.getMainLooper())

    companion object {
        /** The service, while it runs: the bridge is in the same app and sets the sound here. */
        var me: MusicService? = null
        /** Sleep timer: it is kept here, because the pages may be swiped away by then. */
        var sleepAt = 0L                        // elapsedRealtime, 0 = none
        var sleepMin = 0
        var sleepEnd = false                    // when this song ends
        @Volatile var mix = "off"               // off | fade | cross | auto
        @Volatile var mixSecs = 6
        @Volatile var skipSilence = false
        @Volatile var speed = 1f
        @Volatile var pitch = 1f
        fun cacheBytes(ctx: Context) = cache(ctx).cacheSpace
        fun clearCache(ctx: Context) { val c = cache(ctx); for (k in c.keys.toList()) c.removeResource(k); MusicStreams.moved() }

        private var cache: SimpleCache? = null
        /** One for the whole app: a second one on the same folder is an error. */
        @Synchronized private fun cache(ctx: Context): SimpleCache = cache ?: SimpleCache(
            File(ctx.cacheDir, "zane-music"), LeastRecentlyUsedCacheEvictor(250L * 1024 * 1024), StandaloneDatabaseProvider(ctx.applicationContext)
        ).also { cache = it }
    }

    override fun onCreate() {
        super.onCreate()
        val http = OkHttpDataSource.Factory(MusicStreams.net).setUserAgent(MusicStreams.UA)
        val brisk = OkHttpDataSource.Factory(MusicStreams.brisk).setUserAgent(MusicStreams.UA)
        val all = cache(this)
        // the list holds only the song's id; its address is looked up at the moment it is loaded
        val find = androidx.media3.datasource.DataSource.Factory { MusicPieces(brisk, http) }
        val kept = CacheDataSource.Factory().setCache(all).setUpstreamDataSourceFactory(find)
            // The two qualities are two different files: one name for both mixed them up when Wi-Fi changed to mobile data in the middle.
            // A song that is here completely is played from here, whatever the network says.
            .setCacheKeyFactory { spec ->
                val id = spec.key ?: spec.uri.toString()
                if (whole(id)) id else if (whole(id + LOW) || MusicStreams.low(metered())) id + LOW else id
            }
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
        store = kept
        // songs of the phone itself (content://) are read directly, everything else goes through the cache
        val sources = DefaultMediaSourceFactory(this).setDataSourceFactory(DefaultDataSource.Factory(this) { MusicLine(kept, http) { MusicStreams.low(metered()) } })
            // a VPN line that breaks for a moment: tried again a few times before the player gives up
            .setLoadErrorHandlingPolicy(object : DefaultLoadErrorHandlingPolicy() {
                override fun getMinimumLoadableRetryCount(dataType: Int) = 2
                override fun getRetryDelayMsFor(info: androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy.LoadErrorInfo) =
                    if (MusicStreams.refused(info.exception) || MusicStreams.never(info.exception) || MusicStreams.cut(info.exception)) C.TIME_UNSET else super.getRetryDelayMsFor(info)
            })
        fun make(fx: FxProcessor, focus: Boolean) = ExoPlayer.Builder(this, object : DefaultRenderersFactory(this) {
            override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioOutputPlaybackParams: Boolean): AudioSink =
                DefaultAudioSink.Builder(context).setAudioProcessors(arrayOf<AudioProcessor>(fx)).build()
        }).setMediaSourceFactory(sources)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), focus)
            .setHandleAudioBecomingNoisy(true)   // the earphones are pulled out: it stops
            .setWakeMode(C.WAKE_MODE_NETWORK)
            // half a second of sound is enough to begin (it was a whole one and more: heard as a stop between two songs)
            .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(50_000, 50_000, 500, 2000).build())
            .build()
        player = make(FxProcessor(), true)
        // the beginning of the next song is got as soon as this one plays: Next starts at once
        player.preloadConfiguration = ExoPlayer.PreloadConfiguration(12_000_000L)
        tail = make(tailFx, false)
        player.addListener(object : Player.Listener {
            override fun onPositionDiscontinuity(a: Player.PositionInfo, b: Player.PositionInfo, reason: Int) {
                if (reason == Player.DISCONTINUITY_REASON_SEEK && !changing) stopTail()   // somebody chose another song or place
            }
            override fun onMediaItemTransition(x: MediaItem?, reason: Int) {
                val quiet = skipSilence && !inParts(x)
                if (player.skipSilenceEnabled != quiet) player.skipSilenceEnabled = quiet
                soon()
            }
            override fun onTimelineChanged(t: Timeline, reason: Int) { if (reason == Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED) soon() }
            override fun onPlayWhenReadyChanged(on: Boolean, reason: Int) { if (reason == Player.PLAY_WHEN_READY_CHANGE_REASON_END_OF_MEDIA_ITEM) sleepEnd = false; if (!on) { if (tailOn) stopTail() } }
        })
        sound()
        main.post(watch)
        try { (getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager).registerDefaultNetworkCallback(lines) } catch (_: Exception) {}
        val open = PendingIntent.getActivity(this, 71,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra("route", "music"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        session = MediaSession.Builder(this, player).setSessionActivity(open).setCallback(object : MediaSession.Callback {
            // an address never travels with a song between two parts of Android: it is put on again here, from the id only
            override fun onAddMediaItems(s: MediaSession, c: MediaSession.ControllerInfo, items: MutableList<MediaItem>): ListenableFuture<MutableList<MediaItem>> =
                Futures.immediateFuture(items.filter { Regex("[\\w-]{11}").matches(it.mediaId) }
                    .map {
                        // "L_" and a number: a song that is on this phone
                        if (it.mediaId.startsWith("L_")) it.buildUpon().setUri(android.content.ContentUris.withAppendedId(android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, it.mediaId.substring(2).toLongOrNull() ?: 0L)).build()
                        else if (MusicStreams.narrow && !here(it.mediaId)) parts(it)
                        else it.buildUpon().setUri(SONG + it.mediaId).setCustomCacheKey(it.mediaId).build()
                    }.toMutableList())
        }).build()
        me = this
    }

    private fun metered() = (getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager).isActiveNetworkMetered

    private fun whole(key: String): Boolean {
        val all = cache(this)
        val n = ContentMetadata.getContentLength(all.getContentMetadata(key))
        return n > 0 && all.isCached(key, 0, n)
    }
    private fun here(id: String) = whole(id) || whole(id + LOW)

    private fun parts(x: MediaItem) = x.buildUpon().setUri(PARTS + x.mediaId).setCustomCacheKey(null).setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8).build()
    private fun inParts(x: MediaItem?) = x?.localConfiguration?.uri?.toString()?.startsWith(PARTS) == true

    /** The song that plays goes on at the same place on the second way, and so do the ones behind it. False: it is on it already. */
    fun other(id: String): Boolean {
        val i = player.currentMediaItemIndex
        val x = player.currentMediaItem ?: return false
        if (x.mediaId != id || inParts(x) || !Regex("[\\w-]{11}").matches(id) || id.startsWith("L_")) return false
        val pos = player.currentPosition
        android.util.Log.w("ZaneMusic", "song $id goes on in parts at $pos")
        val rest = (i until player.mediaItemCount).map { n -> player.getMediaItemAt(n).let { if (n > i && (it.mediaId.startsWith("L_") || here(it.mediaId))) it else parts(it) } }
        changing = true
        try { player.replaceMediaItems(i, player.mediaItemCount, rest); player.seekTo(i, pos); sound(); player.prepare() } finally { main.post { changing = false } }
        return true
    }
    fun partsNow(id: String) = player.currentMediaItem?.let { it.mediaId == id && inParts(it) } == true

    private val lines = object : android.net.ConnectivityManager.NetworkCallback() {
        private var last: android.net.Network? = null
        override fun onAvailable(n: android.net.Network) {
            if (last != null && last != n) MusicStreams.moved()
            last = n
        }
    }

    // ---- the next songs are made ready while this one plays ----
    // Looking up a song and opening the line takes a second or more: heard as a stop at every "next". Now the addresses of the next three are
    // known and the beginning of the next two is on the phone already, so the next one begins at once.
    private var store: CacheDataSource.Factory? = null
    private val early = java.util.concurrent.Executors.newSingleThreadExecutor()
    @Volatile private var turn = 0
    @Volatile private var writer: CacheWriter? = null
    private val ahead = Runnable {
        val mine = ++turn
        writer?.cancel()
        if (player.mediaItemCount == 0 || MusicStreams.narrow) return@Runnable   // in parts: each part has its own address, nothing to get early
        val i = player.currentMediaItemIndex
        val ids = (1..3).mapNotNull { k -> if (i + k < player.mediaItemCount) player.getMediaItemAt(i + k).mediaId else null }
            .filter { Regex("[\\w-]{11}").matches(it) && !it.startsWith("L_") && it != player.currentMediaItem?.mediaId && !here(it) }.distinct()
        if (ids.isEmpty()) return@Runnable
        val slow = metered()
        val low = MusicStreams.low(slow)
        val from = store ?: return@Runnable
        try {
            early.execute {
                for (id in ids) { if (mine != turn) return@execute; try { MusicStreams.find(id, low) } catch (_: Exception) {} }
                try { Thread.sleep(900) } catch (_: InterruptedException) { return@execute }   // the song that plays comes first
                for (id in ids.take(if (slow) 1 else 2)) {
                    if (mine != turn) return@execute
                    try {
                        val w = CacheWriter(from.createDataSource(), DataSpec.Builder().setUri(SONG + id).setKey(id).setLength(320L shl 10).build(), null, null)
                        writer = w
                        if (mine == turn) w.cache()
                    } catch (_: Exception) {} finally { writer = null }
                }
            }
        } catch (_: java.util.concurrent.RejectedExecutionException) {}
    }
    private fun soon() { main.removeCallbacks(ahead); main.postDelayed(ahead, 350) }

    // ---- from one song to the next ----
    private var changing = false      // this service itself goes to the next song
    private var tailOn = false
    private var ready = ""            // the song the second player has waiting
    private var fadeFrom = 0L
    private var fadeMs = 0L

    fun sound() {
        for (p in listOf(player, tail)) {
            p.playbackParameters = PlaybackParameters(speed.coerceIn(.5f, 2f), pitch.coerceIn(.5f, 2f))
            p.skipSilenceEnabled = skipSilence && !inParts(p.currentMediaItem)   // in parts it made short holes in the sound
        }
        if (mix == "off") { player.volume = 1f; stopTail() }
    }

    private fun stopTail() {
        tail.stop(); tail.clearMediaItems()
        tailOn = false; ready = ""; tailFx.thin = false
        player.volume = 1f
    }

    private val watch = object : Runnable {
        override fun run() {
            if (player.pauseAtEndOfMediaItems != sleepEnd) player.pauseAtEndOfMediaItems = sleepEnd
            if (sleepAt > 0 && android.os.SystemClock.elapsedRealtime() >= sleepAt) { sleepAt = 0; player.pause() }
            try { step() } catch (e: Exception) { android.util.Log.w("ZaneMusic", "mix", e); try { stopTail() } catch (_: Exception) {} }
            main.postDelayed(this, if (tailOn || mix == "fade") 40 else 200)
        }
    }

    private fun step() {
        val t = android.os.SystemClock.elapsedRealtime()
        if (tailOn) {
            val x = ((t - fadeFrom).toFloat() / fadeMs).coerceIn(0f, 1f)
            // both together stay equally loud
            player.volume = kotlin.math.sin(x * Math.PI / 2).toFloat()
            tail.volume = kotlin.math.cos(x * Math.PI / 2).toFloat()
            if (mix == "auto") tailFx.thin = x > .35f
            if (x >= 1f || tail.playbackState == Player.STATE_ENDED) stopTail()
            return
        }
        if (mix == "off" || sleepEnd || !player.isPlaying) return
        val dur = player.duration
        if (dur == C.TIME_UNSET || dur < 40_000) { player.volume = 1f; return }
        val left = dur - player.currentPosition
        if (mix == "fade") {
            val at = minOf(left, player.currentPosition).coerceAtLeast(0)
            player.volume = (at / 3000f).coerceIn(.04f, 1f)
            return
        }
        if (!player.hasNextMediaItem() || player.repeatMode == Player.REPEAT_MODE_ONE) return
        val secs = (if (mix == "auto") maxOf(8, mixSecs) else mixSecs) * 1000L
        val id = player.currentMediaItem?.mediaId ?: return
        if (left < secs + 7000 && left > secs + 300 && ready != id) {   // the end of this song is made ready in the second player
            ready = id
            tail.volume = 0f
            tail.setMediaItem(player.currentMediaItem!!, dur - secs)
            tail.playWhenReady = false
            tail.prepare()
        }
        if (left <= secs && ready == id && tail.playbackState == Player.STATE_READY) {
            tail.seekTo(player.currentPosition + 60)
            tail.volume = 1f
            tail.play()
            changing = true
            try { player.volume = 0f; player.seekToNextMediaItem() } finally { main.post { changing = false } }
            fadeFrom = t; fadeMs = minOf(secs, left).coerceAtLeast(1500)
            tailOn = true
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    /** Zanebot is swiped away: the music goes on when it plays, otherwise nothing stays behind. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        val p = session?.player
        if (p == null || !p.playWhenReady || p.mediaItemCount == 0) stopSelf()
    }

    override fun onDestroy() {
        main.removeCallbacks(watch)
        sleepAt = 0; sleepEnd = false
        main.removeCallbacks(ahead)
        turn++; writer?.cancel(); early.shutdownNow()
        try { (getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager).unregisterNetworkCallback(lines) } catch (_: Exception) {}
        me = null
        session?.release()
        session = null
        player.release()
        tail.release()
        super.onDestroy()
    }
}

/** Between the pages (music.dart) and the player. Everything here runs on the main thread. */
object MusicBridge : Player.Listener, EventChannel.StreamHandler {
    private var ctl: MediaController? = null
    private var asked: ListenableFuture<MediaController>? = null
    private val waiting = ArrayList<Pair<(MediaController) -> Unit, () -> Unit>>()
    private var sink: EventChannel.EventSink? = null
    private var skipped = 0
    private val main = Handler(Looper.getMainLooper())
    private var retried = ""
    private var again = 0                     // how often a song that plays was tried again after the line broke

    private fun with(ctx: Context, fail: () -> Unit, run: (MediaController) -> Unit) {
        ctl?.let { if (it.isConnected) return run(it) else { it.release(); ctl = null } }
        waiting.add(run to fail)
        if (asked != null) return
        connect(ctx.applicationContext, 0)
    }

    private fun connect(app: Context, go: Int) {
        val f = MediaController.Builder(app, SessionToken(app, ComponentName(app, MusicService::class.java))).buildAsync()
        asked = f
        f.addListener({
            if (asked !== f) return@addListener
            asked = null
            val c = try { f.get() } catch (e: Exception) { null }
            val list = ArrayList(waiting); waiting.clear()
            if (c == null) { list.forEach { it.second() } } else {
                ctl = c
                c.addListener(this)
                list.forEach { it.first(c) }
                send()
            }
        }, ContextCompat.getMainExecutor(app))
        // Android sometimes does not answer: then every song waited for ever
        main.postDelayed({
            if (asked === f) {
                asked = null
                MediaController.releaseFuture(f)
                if (go < 1) connect(app, go + 1) else { val list = ArrayList(waiting); waiting.clear(); list.forEach { it.second() } }
            }
        }, 8000)
    }

    private fun item(m: Map<*, *>): MediaItem {
        fun s(k: String) = (m[k] as? String).orEmpty()
        val id = s("id")
        val more = Bundle().apply { putLong("ms", (m["ms"] as? Number)?.toLong() ?: 0L); putString("thumb", s("thumb")) }
        return MediaItem.Builder().setMediaId(id).setMediaMetadata(
            MediaMetadata.Builder().setTitle(s("title")).setArtist(s("artist")).setAlbumTitle(s("album").ifEmpty { null })
                .setArtworkUri(s("art").takeIf { it.startsWith("https://") }?.let { Uri.parse(it) }).setIsBrowsable(false).setIsPlayable(true).setExtras(more).build()
        ).build()
    }

    private fun items(call: MethodCall) = (call.argument<List<Map<String, Any?>>>("songs") ?: emptyList()).map { item(it) }

    /** The Sound, Mix and Settings pages. Kept in the app's own settings (Dart), sent here at the start and with every change. */
    private fun sound(call: MethodCall) {
        fun f(k: String, d: Float) = (call.argument<Number>(k))?.toFloat() ?: d
        val eq = (call.argument<List<Number>>("eq") ?: emptyList()).map { it.toFloat() }
        Fx.now = Fx(call.argument<Boolean>("on") ?: false, FloatArray(5) { eq.getOrElse(it) { 0f } }, f("bass", 0f), f("reverb", 0f).coerceIn(0f, 1f), call.argument<Boolean>("orbit") ?: false,
            f("rpm", 8f).coerceIn(1f, 40f), call.argument<Boolean>("level") ?: false)
        val on = Fx.now.on
        MusicService.speed = if (on) f("speed", 1f) else 1f
        MusicService.pitch = if (on) f("pitch", 1f) else 1f
        MusicService.mix = call.argument<String>("mix") ?: "off"
        MusicService.mixSecs = (call.argument<Int>("secs") ?: 6).coerceIn(2, 12)
        MusicService.skipSilence = call.argument<Boolean>("silence") ?: false
        MusicStreams.wifi = call.argument<String>("wifi") ?: "high"
        MusicStreams.mobile = call.argument<String>("mobile") ?: "high"
        MusicService.me?.sound()
    }

    /** The songs that are on this phone. */
    private fun local(ctx: Context): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val a = android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        ctx.contentResolver.query(a, arrayOf("_id", "title", "artist", "album", "duration"), "is_music != 0 AND duration > 30000", null, "title COLLATE NOCASE ASC")?.use { c ->
            while (c.moveToNext() && out.size < 3000) {
                val n = c.getLong(0)
                if (n > 999_999_999L) continue
                out.add(mapOf("id" to "L_" + n.toString().padStart(9, '0'), "title" to (c.getString(1) ?: ""), "artist" to (c.getString(2) ?: "").replace("<unknown>", ""), "album" to (c.getString(3) ?: ""), "ms" to c.getLong(4)))
            }
        }
        return out
    }

    fun call(ctx: Context, call: MethodCall, result: MethodChannel.Result) {
        val app = ctx.applicationContext
        when (call.method) {
            "sound" -> { sound(call); return result.success(true) }
            "sleep" -> {
                val m = call.argument<Int>("min") ?: -1
                MusicService.sleepMin = m
                MusicService.sleepEnd = m == 0
                MusicService.sleepAt = if (m > 0) android.os.SystemClock.elapsedRealtime() + m * 60_000L else 0L
                return result.success(true)
            }
            "warm" -> {
                val metered = try { (app.getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager).isActiveNetworkMetered } catch (_: Exception) { false }
                MusicStreams.warm(app, call.argument<List<String>>("ids") ?: emptyList(), MusicStreams.low(metered))
                return result.success(true)
            }
            "local", "cacheSize", "cacheClear" -> {
                Thread {
                    val r: Any? = try {
                        when (call.method) { "local" -> local(app); "cacheSize" -> MusicService.cacheBytes(app); else -> { MusicService.clearCache(app); 0L } }
                    } catch (e: Exception) { null }
                    main.post { if (r == null) result.error("music", "failed", null) else result.success(r) }
                }.start()
                return
            }
        }
        with(ctx, { result.error("music", "not ready", null) }) { c ->
            try {
                // the player was closed by Android meanwhile and knows no songs: the pages send the list again
                if (c.mediaItemCount == 0 && (call.method == "play" || call.method == "jump")) { result.error("empty", null, null); return@with }
                when (call.method) {
                    "set" -> {
                        val l = items(call)
                        retried = ""; again = 0; main.removeCallbacks(redo)
                        c.setMediaItems(l, (call.argument<Int>("at") ?: 0).coerceIn(0, maxOf(0, l.size - 1)), (call.argument<Number>("pos"))?.toLong() ?: C.TIME_UNSET)
                        c.prepare(); if (call.argument<Boolean>("play") == false) c.pause() else c.play()
                    }
                    "play" -> { if (c.playbackState == Player.STATE_IDLE || c.playerError != null) c.prepare(); if (c.playbackState == Player.STATE_ENDED) c.seekTo(0, 0); c.play() }
                    "pause" -> c.pause()
                    "seek" -> c.seekTo((call.argument<Number>("ms") ?: 0).toLong())
                    "jump" -> { c.seekToDefaultPosition((call.argument<Int>("at") ?: 0).coerceIn(0, maxOf(0, c.mediaItemCount - 1))); if (c.playbackState == Player.STATE_IDLE) c.prepare(); c.play() }
                    "add" -> { c.addMediaItems((call.argument<Int>("at") ?: c.mediaItemCount).coerceIn(0, c.mediaItemCount), items(call)); if (c.playbackState == Player.STATE_IDLE) c.prepare() }
                    // everything after the song that plays is replaced (shuffle on and off, a song moved in the list)
                    "tail" -> {
                        val from = c.currentMediaItemIndex + 1
                        if (c.mediaItemCount > from) c.removeMediaItems(from, c.mediaItemCount)
                        c.addMediaItems(items(call))
                    }
                    "remove" -> { val i = call.argument<Int>("at") ?: -1; if (i in 0 until c.mediaItemCount) c.removeMediaItem(i) }
                    "repeat" -> c.repeatMode = when (call.argument<Int>("mode")) { 1 -> Player.REPEAT_MODE_ALL; 2 -> Player.REPEAT_MODE_ONE; else -> Player.REPEAT_MODE_OFF }
                    "stop" -> { c.stop(); c.clearMediaItems() }
                    "state" -> { result.success(state(c, true)); return@with }
                    else -> { result.notImplemented(); return@with }
                }
                result.success(true)
            } catch (e: Exception) { result.error("music", e.message, null) }
        }
    }

    private fun state(c: MediaController, list: Boolean): Map<String, Any?> {
        val m = HashMap<String, Any?>()
        if (list) m["sleep"] = if (MusicService.sleepEnd) listOf(0, 0L) else if (MusicService.sleepAt > 0) listOf(MusicService.sleepMin, MusicService.sleepAt - android.os.SystemClock.elapsedRealtime()) else null
        m["at"] = c.currentMediaItemIndex
        m["id"] = c.currentMediaItem?.mediaId ?: ""
        m["count"] = c.mediaItemCount
        m["play"] = c.playWhenReady && c.playbackState != Player.STATE_ENDED && c.playerError == null
        m["load"] = c.playWhenReady && c.playbackState == Player.STATE_BUFFERING
        m["end"] = c.playbackState == Player.STATE_ENDED
        m["pos"] = maxOf(0L, c.currentPosition)
        m["dur"] = if (c.duration == C.TIME_UNSET) 0L else c.duration
        m["repeat"] = when (c.repeatMode) { Player.REPEAT_MODE_ALL -> 1; Player.REPEAT_MODE_ONE -> 2; else -> 0 }
        if (list) m["songs"] = (0 until c.mediaItemCount).map { i ->
            val x = c.getMediaItemAt(i); val d = x.mediaMetadata
            mapOf("id" to x.mediaId, "title" to (d.title?.toString() ?: ""), "artist" to (d.artist?.toString() ?: ""), "album" to (d.albumTitle?.toString() ?: ""),
                "thumb" to (d.extras?.getString("thumb") ?: ""), "ms" to (d.extras?.getLong("ms") ?: 0L))
        }
        return m
    }

    private fun send(extra: Map<String, Any?> = emptyMap()) {
        val c = ctl ?: return
        sink?.success(state(c, false) + extra)
        // the app was closed and only the music goes on: nobody else puts the next song in place of one that does not play
        if (sink == null && extra["err"] == "song" && c.hasNextMediaItem() && skipped < 5) {
            skipped++
            c.seekToNextMediaItem(); c.prepare(); c.play()
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            if (sink == null) return
            if (ctl?.isPlaying == true) send()
            try { stuck() } catch (_: Exception) {}
            main.postDelayed(this, 1000)
        }
    }

    // ---- a song that is waited for and does not come ----
    private var dry = 0
    private var kicks = 0
    private var had = ""

    private fun stuck() {
        val c = ctl ?: return
        if (!c.playWhenReady || c.playbackState != Player.STATE_BUFFERING) { dry = 0; if (c.isPlaying) kicks = 0; return }
        val id = c.currentMediaItem?.mediaId ?: ""
        val has = "$id ${c.bufferedPosition}"
        if (!had.startsWith("$id ")) kicks = 0
        if (has != had) { had = has; dry = 0; return }
        if (++dry < 20) return
        dry = 0
        android.util.Log.w("ZaneMusic", "stuck $id, $kicks")
        MusicStreams.forget(id); MusicStreams.fresh()
        if (kicks++ < 2) { c.stop(); c.prepare() } else { kicks = 0; c.pause(); c.stop(); send(mapOf("err" to "net")) }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        main.removeCallbacks(tick); main.post(tick)
        send()
    }

    override fun onCancel(arguments: Any?) { sink = null; main.removeCallbacks(tick) }

    override fun onEvents(player: Player, events: Player.Events) {
        if (events.contains(Player.EVENT_IS_PLAYING_CHANGED) && player.isPlaying) { retried = ""; again = 0; skipped = 0 }
        send()
    }

    override fun onPlayerError(error: PlaybackException) {
        val c = ctl ?: return
        val id = c.currentMediaItem?.mediaId ?: ""
        android.util.Log.w("ZaneMusic", "song $id: ${error.errorCodeName}", error)
        val why = MusicStreams.fault(id)
        // the file stops in the middle (a VPN): the same song goes on by itself on the other way
        if ((why == "cut" || MusicStreams.cut(error)) && MusicService.me?.other(id) == true) return send()
        if (why == "vpn" || MusicStreams.refused(error)) return send(mapOf("err" to "vpn"))
        if (MusicStreams.offline(error) || error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED || error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT) {
            // the VPN changes its server or the signal is gone for a moment: the song goes on by itself when the line is back
            if (c.playWhenReady && again < 8) {
                again++
                main.removeCallbacks(redo)
                main.postDelayed(redo, minOf(15_000L, 2000L * again))
            }
            return send(mapOf("err" to "net"))
        }
        if (why == "song" || MusicStreams.never(error)) return send(mapOf("err" to "song"))
        // an address can end early, or belong to another VPN server: look it up once more before giving up
        if (id.isNotEmpty() && retried != id) {
            retried = id
            MusicStreams.forget(id)
            c.prepare()
            return
        }
        send(mapOf("err" to if (MusicService.me?.partsNow(id) == true) "vpn" else "song"))
    }

    private val redo = Runnable {
        val c = ctl ?: return@Runnable
        if (c.playWhenReady && c.playerError != null) { MusicStreams.forget(c.currentMediaItem?.mediaId ?: ""); c.prepare() }
    }
}
