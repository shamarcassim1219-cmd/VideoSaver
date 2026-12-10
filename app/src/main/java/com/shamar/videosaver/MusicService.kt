package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.widget.Toast
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.io.File
import kotlin.concurrent.thread

/**
 * Background player: songs on the phone and songs from YouTube keep playing with the screen off or in other apps.
 * When one ends the next of the list plays; a YouTube list never runs dry, it keeps adding "more like this"
 * songs (autoplay). Controls are in the notification and on the lock screen.
 */
class MusicService : Service() {
    /**
     * [uri] is a file / content address for songs on the phone. For a YouTube song [uri] is empty and [ytUrl] is set:
     * the sound link is looked up right before it plays (those links expire).
     */
    class Track(
        val uri: String, val name: String, val mime: String,
        val ytUrl: String = "", val artist: String = "", val thumb: String = "", val secs: Int = 0, val auto: Boolean = false
    ) {
        val isYt: Boolean get() = ytUrl.isNotEmpty()
        val title: String get() = if (isYt) name else name.substringBeforeLast('.')
    }

    companion object {
        var inst: MusicService? = null
            private set
        var queue: List<Track> = emptyList()
            private set
        var index = 0
            private set
        var shuffle = false
        /** 0 = off, 1 = whole list, 2 = this song */
        var repeat = 0

        fun start(c: Context, list: List<Track>, at: Int, positionMs: Int = 0) {
            if (MusicGate.OFF || list.isEmpty()) return
            queue = list
            index = at.coerceIn(0, list.size - 1)
            c.startForegroundService(Intent(c, MusicService::class.java).setAction("play_new").putExtra("pos", positionMs))
        }

        /** Adds songs to the end of the running list; with nothing playing they simply start. */
        fun addToQueue(c: Context, l: List<Track>) {
            if (l.isEmpty()) return
            if (inst == null || queue.isEmpty()) start(c, l, 0) else queue = queue + l
        }

        fun send(c: Context, action: String) {
            if (inst != null) c.startService(Intent(c, MusicService::class.java).setAction(action))
        }
    }

    private val h = Handler(Looper.getMainLooper())
    private var mp: MediaPlayer? = null
    private var session: MediaSession? = null
    private var lock: PowerManager.WakeLock? = null
    private var focus: AudioFocusRequest? = null
    private var playGen = 0            // every new song gets a number; late answers of an older song are dropped
    private var fails = 0              // songs in a row that could not play
    private var fallbackTried = false
    private var curSrc = ""
    private var art: Bitmap? = null
    private var artKey = ""
    var prepared = false
        private set
    /** true while the sound link of a YouTube song is being found / buffered */
    var loading = false
        private set

    val current: Track? get() = queue.getOrNull(index)
    val playing: Boolean get() = try { mp?.isPlaying == true } catch (e: Exception) { false }
    val position: Int get() = try { if (prepared) mp?.currentPosition ?: 0 else 0 } catch (e: Exception) { 0 }
    val duration: Int get() = try { if (prepared) mp?.duration ?: 0 else 0 } catch (e: Exception) { 0 }

    override fun onBind(i: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        inst = this
        try { cacheDir.listFiles()?.filter { it.name.startsWith("yt_") }?.forEach { it.delete() } } catch (e: Exception) { }
        getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel("music", "Music player", NotificationManager.IMPORTANCE_LOW))
        session = MediaSession(this, "vidro").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = resume()
                override fun onPause() = pause()
                override fun onSkipToNext() = next()
                override fun onSkipToPrevious() = prev()
                override fun onSeekTo(pos: Long) = seek(pos.toInt())
                override fun onStop() = stopAll()
            })
            isActive = true
        }
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        lock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "vidro:music").apply { setReferenceCounted(false) }
        startForeground(43, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
    }

    override fun onStartCommand(i: Intent?, flags: Int, id: Int): Int {
        when (i?.action) {
            "play_new" -> { fails = 0; playIndex(index, i.getIntExtra("pos", 0)) }
            "toggle" -> if (playing) pause() else resume()
            "next" -> next()
            "prev" -> prev()
            "stop" -> stopAll()
        }
        return START_NOT_STICKY
    }

    private fun askFocus(): Boolean {
        val am = getSystemService(AudioManager::class.java)
        val f = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setOnAudioFocusChangeListener { ch -> if (ch == AudioManager.AUDIOFOCUS_LOSS || ch == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) pause() }
            .build()
        focus = f
        return am.requestAudioFocus(f) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun playIndex(at: Int, startMs: Int = 0) {
        val t = queue.getOrNull(at) ?: run { stopAll(); return }
        index = at
        prepared = false
        fallbackTried = false
        val my = ++playGen
        try { mp?.release() } catch (e: Exception) { }
        mp = null
        if (t.isYt && t.uri.isEmpty()) {
            // a YouTube song: find its sound (and the songs that go with it) first
            loading = true
            update()
            thread {
                try {
                    val info = YouTube.load(t.ytUrl)
                    val a = YouTube.bestAudio(info) ?: throw Exception("No audio")
                    val src = a.content
                    // keep the list from running dry: when few songs are left, fetch more like this one
                    val more = if (queue.size - at <= 4) related(info, t) else emptyList()
                    h.post {
                        if (my != playGen) return@post
                        if (more.isNotEmpty()) addMore(more)
                        startPlayer(src, YouTube.playHeaders(src), startMs, my)
                    }
                } catch (e: Exception) {
                    h.post { if (my == playGen) failed() }
                }
            }
            return
        }
        startPlayer(t.uri, emptyMap(), startMs, my)
    }

    private fun startPlayer(src: String, headers: Map<String, String>, startMs: Int, my: Int) {
        curSrc = src
        try { mp?.release() } catch (e: Exception) { }
        val m = MediaPlayer()
        mp = m
        prepared = false
        m.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
        m.setWakeMode(this, PowerManager.PARTIAL_WAKE_LOCK)
        m.setOnPreparedListener {
            if (my != playGen) return@setOnPreparedListener
            prepared = true
            loading = false
            fails = 0
            if (startMs > 0) it.seekTo(startMs)
            if (askFocus()) it.start()
            update()
        }
        m.setOnCompletionListener { if (my == playGen) next(auto = true) }
        m.setOnErrorListener { _, _, _ -> if (my == playGen) playError(); true }
        try {
            if (headers.isEmpty()) m.setDataSource(this, Uri.parse(src)) else m.setDataSource(this, Uri.parse(src), headers)
            m.prepareAsync()
        } catch (e: Exception) {
            playError()
            return
        }
        update()
    }

    /** A YouTube link that the player refuses is downloaded first (the fast downloader) and played from the file. */
    private fun playError() {
        val t = current
        if (t != null && t.isYt && !fallbackTried && curSrc.startsWith("http")) {
            fallbackTried = true
            val my = playGen
            val src = curSrc
            loading = true
            update()
            thread {
                val f = File(cacheDir, "yt_" + (try { Uri.parse(t.ytUrl).getQueryParameter("v") } catch (e: Exception) { null } ?: "x") + ".m4a")
                try {
                    if (!f.exists() || f.length() < 1000) YouTube.fetchTo(src, f) { _, _ -> }
                    h.post { if (my == playGen) startPlayer(Uri.fromFile(f).toString(), emptyMap(), 0, my) }
                } catch (e: Exception) {
                    try { f.delete() } catch (x: Exception) { }
                    h.post { if (my == playGen) failed() }
                }
            }
            return
        }
        failed()
    }

    /** This song cannot play: try the next one, but give up after three in a row (no internet). */
    private fun failed() {
        loading = false
        if (++fails >= 3) {
            fails = 0
            try { mp?.release() } catch (e: Exception) { }
            mp = null
            prepared = false
            Toast.makeText(this, "Could not play. Check the internet and try again.", Toast.LENGTH_LONG).show()
            update()
            return
        }
        next(auto = true)
    }

    /** Songs "more like" [t]: what YouTube lists next to it, or else more songs by the same singer. Background thread only. */
    private fun related(info: StreamInfo?, t: Track): List<Track> {
        val have = queue.map { it.ytUrl }.toHashSet()
        var items: List<StreamInfoItem> = try {
            info?.relatedItems?.filterIsInstance<StreamInfoItem>().orEmpty()
        } catch (e: Exception) { emptyList() }
        items = items.filter { it.duration in 61..900 && it.url !in have }
        if (items.size < 4) {
            try {
                val q = t.artist.ifBlank { t.title }
                items = (items + YouTube.searchSongs(q).filter { it.duration in 61..900 && it.url !in have }).distinctBy { it.url }
            } catch (e: Exception) { }
        }
        return items.take(12).map { YtMusic.toTrack(YtMusic.fromItem(it), true) }
    }

    private fun addMore(l: List<Track>) {
        val have = queue.map { it.ytUrl }.toHashSet()
        val fresh = l.filter { it.ytUrl !in have }
        if (fresh.isNotEmpty()) queue = queue + fresh
    }

    fun resume() { try { if (prepared && askFocus()) mp?.start() } catch (e: Exception) { }; update() }
    fun pause() { try { mp?.pause() } catch (e: Exception) { }; update() }
    fun seek(ms: Int) { try { mp?.seekTo(ms) } catch (e: Exception) { }; update() }
    fun jump(at: Int) { fails = 0; playIndex(at) }

    fun next(auto: Boolean = false) {
        if (auto && repeat == 2 && current != null) { playIndex(index); return }
        if (shuffle && queue.size > 1) {
            var r = index
            while (r == index) r = queue.indices.random()
            playIndex(r)
            return
        }
        if (index + 1 < queue.size) { playIndex(index + 1); return }
        val t = current
        if (t != null && t.isYt && repeat != 1) { moreThenNext(t, auto); return }
        if (repeat == 1 || !auto) playIndex(0)
        else { pause(); prepared = false; update() }
    }

    /** End of a YouTube list: look for more songs like the last one, then go on. */
    private fun moreThenNext(t: Track, auto: Boolean) {
        val my = playGen
        loading = true
        update()
        thread {
            val more = try { related(null, t) } catch (e: Exception) { emptyList() }
            h.post {
                if (my != playGen) return@post
                loading = false
                if (more.isNotEmpty()) { addMore(more); playIndex(index + 1) }
                else if (auto) { pause(); prepared = false; update() }
                else playIndex(0)
            }
        }
    }

    fun prev() {
        if (position > 4000 || index == 0) seek(0) else playIndex(index - 1)
    }

    fun stopAll() {
        playGen++
        try { mp?.release() } catch (e: Exception) { }
        mp = null
        prepared = false
        loading = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun action(icon: Int, title: String, act: String) = Notification.Action.Builder(
        android.graphics.drawable.Icon.createWithResource(this, icon), title,
        PendingIntent.getService(this, act.hashCode(), Intent(this, MusicService::class.java).setAction(act), PendingIntent.FLAG_IMMUTABLE)
    ).build()

    private fun notification(): Notification {
        val t = current
        val open = PendingIntent.getActivity(this, 44, Intent(this, MusicActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
        val b = Notification.Builder(this, "music")
            .setSmallIcon(R.drawable.ic_stat_vidro)
            .setContentTitle(t?.title ?: "Vidro player")
            .setContentText(when {
                loading -> "Loading…"
                t != null && t.artist.isNotEmpty() -> t.artist
                queue.size > 1 -> "${index + 1} of ${queue.size}"
                else -> "Vidro"
            })
            .setContentIntent(open)
            .setOngoing(playing)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action(R.drawable.ic_prev, "Previous", "prev"))
            .addAction(if (playing) action(R.drawable.ic_pause, "Pause", "toggle") else action(R.drawable.ic_play, "Play", "toggle"))
            .addAction(action(R.drawable.ic_next, "Next", "next"))
            .addAction(action(R.drawable.ic_close, "Close", "stop"))
            .setStyle(Notification.MediaStyle().setMediaSession(session?.sessionToken).setShowActionsInCompactView(0, 1, 2))
        art?.let { b.setLargeIcon(it) }
        return b.build()
    }

    /** The cover of a YouTube song, for the notification and the lock screen. */
    private fun loadArt() {
        val th = current?.thumb.orEmpty()
        if (th == artKey) return
        artKey = th
        art = null
        if (th.isEmpty()) return
        thread {
            val b = try { YtMusic.Art.fetchSquare(th.replace("mqdefault", "maxresdefault"), th) } catch (e: Throwable) { null }
            h.post { if (artKey == th && b != null) { art = b; update() } }
        }
    }

    private fun update() {
        val s = session ?: return
        loadArt()
        val md = android.media.MediaMetadata.Builder()
            .putString(android.media.MediaMetadata.METADATA_KEY_TITLE, current?.title ?: "")
            .putString(android.media.MediaMetadata.METADATA_KEY_ARTIST, current?.artist ?: "")
            .putLong(android.media.MediaMetadata.METADATA_KEY_DURATION, duration.toLong())
        art?.let { md.putBitmap(android.media.MediaMetadata.METADATA_KEY_ALBUM_ART, it) }
        s.setMetadata(md.build())
        s.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SEEK_TO or PlaybackState.ACTION_STOP)
            .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED, position.toLong(), 1f)
            .build())
        if (playing) lock?.acquire(3 * 60 * 60 * 1000L) else try { lock?.release() } catch (e: Exception) { }
        try { getSystemService(NotificationManager::class.java).notify(43, notification()) } catch (e: Exception) { }
    }

    override fun onDestroy() {
        inst = null
        playGen++
        try { mp?.release() } catch (e: Exception) { }
        session?.release()
        try { lock?.release() } catch (e: Exception) { }
        focus?.let { getSystemService(AudioManager::class.java).abandonAudioFocusRequest(it) }
        super.onDestroy()
    }
}
