package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.IBinder
import android.os.PowerManager

/**
 * Background player for downloaded files: songs and videos (as sound) keep playing with the screen off or in
 * other apps, and when one ends the next file of the list plays. Controls are in the notification and on the lock screen.
 */
class MusicService : Service() {
    class Track(val uri: String, val name: String, val mime: String)

    companion object {
        var inst: MusicService? = null
            private set
        var queue: List<Track> = emptyList()
            private set
        var index = 0
            private set

        fun start(c: Context, list: List<Track>, at: Int, positionMs: Int = 0) {
            if (list.isEmpty()) return
            queue = list
            index = at.coerceIn(0, list.size - 1)
            c.startForegroundService(Intent(c, MusicService::class.java).setAction("play_new").putExtra("pos", positionMs))
        }

        fun send(c: Context, action: String) {
            if (inst != null) c.startService(Intent(c, MusicService::class.java).setAction(action))
        }
    }

    private var mp: MediaPlayer? = null
    private var session: MediaSession? = null
    private var lock: PowerManager.WakeLock? = null
    private var focus: AudioFocusRequest? = null
    var prepared = false
        private set

    val current: Track? get() = queue.getOrNull(index)
    val playing: Boolean get() = try { mp?.isPlaying == true } catch (e: Exception) { false }
    val position: Int get() = try { if (prepared) mp?.currentPosition ?: 0 else 0 } catch (e: Exception) { 0 }
    val duration: Int get() = try { if (prepared) mp?.duration ?: 0 else 0 } catch (e: Exception) { 0 }

    override fun onBind(i: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        inst = this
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
            "play_new" -> playIndex(index, i.getIntExtra("pos", 0))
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
        try { mp?.release() } catch (e: Exception) { }
        val m = MediaPlayer()
        mp = m
        m.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
        m.setWakeMode(this, PowerManager.PARTIAL_WAKE_LOCK)
        m.setOnPreparedListener {
            prepared = true
            if (startMs > 0) it.seekTo(startMs)
            if (askFocus()) it.start()
            update()
        }
        m.setOnCompletionListener { next(auto = true) }
        m.setOnErrorListener { _, _, _ -> next(auto = true); true }
        try {
            m.setDataSource(this, Uri.parse(t.uri))
            m.prepareAsync()
        } catch (e: Exception) {
            next(auto = true)
            return
        }
        update()
    }

    fun resume() { try { if (prepared && askFocus()) mp?.start() } catch (e: Exception) { }; update() }
    fun pause() { try { mp?.pause() } catch (e: Exception) { }; update() }
    fun seek(ms: Int) { try { mp?.seekTo(ms) } catch (e: Exception) { }; update() }
    fun jump(at: Int) = playIndex(at)

    fun next(auto: Boolean = false) {
        if (index + 1 < queue.size) playIndex(index + 1)
        else if (auto) { pause(); prepared = false; update() } else playIndex(0)
    }

    fun prev() {
        if (position > 4000 || index == 0) seek(0) else playIndex(index - 1)
    }

    fun stopAll() {
        try { mp?.release() } catch (e: Exception) { }
        mp = null
        prepared = false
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
        return Notification.Builder(this, "music")
            .setSmallIcon(R.drawable.ic_stat_vidro)
            .setContentTitle(t?.name?.substringBeforeLast('.') ?: "Vidro player")
            .setContentText(if (queue.size > 1) "${index + 1} of ${queue.size}" else "Vidro")
            .setContentIntent(open)
            .setOngoing(playing)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action(R.drawable.ic_prev, "Previous", "prev"))
            .addAction(if (playing) action(R.drawable.ic_pause, "Pause", "toggle") else action(R.drawable.ic_play, "Play", "toggle"))
            .addAction(action(R.drawable.ic_next, "Next", "next"))
            .addAction(action(R.drawable.ic_close, "Close", "stop"))
            .setStyle(Notification.MediaStyle().setMediaSession(session?.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build()
    }

    private fun update() {
        val s = session ?: return
        s.setMetadata(android.media.MediaMetadata.Builder()
            .putString(android.media.MediaMetadata.METADATA_KEY_TITLE, current?.name?.substringBeforeLast('.') ?: "")
            .putLong(android.media.MediaMetadata.METADATA_KEY_DURATION, duration.toLong())
            .build())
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
        try { mp?.release() } catch (e: Exception) { }
        session?.release()
        try { lock?.release() } catch (e: Exception) { }
        focus?.let { getSystemService(AudioManager::class.java).abandonAudioFocusRequest(it) }
        super.onDestroy()
    }
}
