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
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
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

/** Plays Zane Music, also with the screen off. Android shows the buttons in the notification and on the lock screen by itself. */
@OptIn(UnstableApi::class)
class MusicService : MediaSessionService() {
    private var session: MediaSession? = null

    companion object {
        private var cache: SimpleCache? = null
        /** One for the whole app: a second one on the same folder is an error. */
        @Synchronized private fun cache(ctx: Context): SimpleCache = cache ?: SimpleCache(
            File(ctx.cacheDir, "zane-music"), LeastRecentlyUsedCacheEvictor(250L * 1024 * 1024), StandaloneDatabaseProvider(ctx.applicationContext)
        ).also { cache = it }
    }

    override fun onCreate() {
        super.onCreate()
        val http = DefaultHttpDataSource.Factory().setUserAgent(MusicStreams.UA).setConnectTimeoutMs(12_000).setReadTimeoutMs(15_000)
        // the list holds only the song's id; its address is looked up at the moment it is loaded
        val find = ResolvingDataSource.Factory(http) { spec ->
            if (spec.uri.scheme != "zane") return@Factory spec
            val f = MusicStreams.find(spec.uri.lastPathSegment ?: "")
            val b = spec.buildUpon().setUri(Uri.parse(f.url))
            if (spec.length == C.LENGTH_UNSET.toLong() && f.bytes > spec.position) b.setLength(f.bytes - spec.position)
            b.build()
        }
        val kept = CacheDataSource.Factory().setCache(cache(this)).setUpstreamDataSourceFactory(find)
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
        val player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(this).setDataSourceFactory(kept))
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
            .setHandleAudioBecomingNoisy(true)   // the earphones are pulled out: it stops
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        val open = PendingIntent.getActivity(this, 71,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra("route", "music"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        session = MediaSession.Builder(this, player).setSessionActivity(open).setCallback(object : MediaSession.Callback {
            // an address never travels with a song between two parts of Android: it is put on again here, from the id only
            override fun onAddMediaItems(s: MediaSession, c: MediaSession.ControllerInfo, items: MutableList<MediaItem>): ListenableFuture<MutableList<MediaItem>> =
                Futures.immediateFuture(items.filter { Regex("[\\w-]{11}").matches(it.mediaId) }
                    .map { it.buildUpon().setUri(SONG + it.mediaId).setCustomCacheKey(it.mediaId).build() }.toMutableList())
        }).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    /** Zanebot is swiped away: the music goes on when it plays, otherwise nothing stays behind. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        val p = session?.player
        if (p == null || !p.playWhenReady || p.mediaItemCount == 0) stopSelf()
    }

    override fun onDestroy() {
        session?.run { player.release(); release() }
        session = null
        super.onDestroy()
    }
}

/** Between the pages (music.dart) and the player. Everything here runs on the main thread. */
object MusicBridge : Player.Listener, EventChannel.StreamHandler {
    private var ctl: MediaController? = null
    private var asked: ListenableFuture<MediaController>? = null
    private val waiting = ArrayList<Pair<(MediaController) -> Unit, () -> Unit>>()
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())
    private var retried = ""

    private fun with(ctx: Context, fail: () -> Unit, run: (MediaController) -> Unit) {
        ctl?.let { if (it.isConnected) return run(it) else { it.release(); ctl = null } }
        waiting.add(run to fail)
        if (asked != null) return
        val app = ctx.applicationContext
        val f = MediaController.Builder(app, SessionToken(app, ComponentName(app, MusicService::class.java))).buildAsync()
        asked = f
        f.addListener({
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

    fun call(ctx: Context, call: MethodCall, result: MethodChannel.Result) {
        with(ctx, { result.error("music", "not ready", null) }) { c ->
            try {
                when (call.method) {
                    "set" -> {
                        val l = items(call)
                        retried = ""
                        c.setMediaItems(l, (call.argument<Int>("at") ?: 0).coerceIn(0, maxOf(0, l.size - 1)), C.TIME_UNSET)
                        c.prepare(); c.play()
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
    }

    private val tick = object : Runnable {
        override fun run() {
            if (sink == null) return
            if (ctl?.isPlaying == true) send()
            main.postDelayed(this, 1000)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        main.removeCallbacks(tick); main.post(tick)
        send()
    }

    override fun onCancel(arguments: Any?) { sink = null; main.removeCallbacks(tick) }

    override fun onEvents(player: Player, events: Player.Events) {
        if (events.contains(Player.EVENT_IS_PLAYING_CHANGED) && player.isPlaying) retried = ""
        send()
    }

    override fun onPlayerError(error: PlaybackException) {
        val c = ctl ?: return
        val id = c.currentMediaItem?.mediaId ?: ""
        android.util.Log.w("ZaneMusic", "song $id: ${error.errorCodeName}", error)
        // an address can end early: look it up once more before giving up
        if (id.isNotEmpty() && retried != id) {
            retried = id
            MusicStreams.forget(id)
            c.prepare()
            return
        }
        val net = error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED || error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT
        send(mapOf("err" to if (net) "net" else "song"))
    }
}
