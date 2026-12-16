package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.database.Cursor
import android.database.MatrixCursor
import android.media.AudioManager
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Voice Call Recorder tool. Android has no per-app "a WhatsApp call started" signal without an
 * accessibility service — but the OS does set a single, documented, system-wide audio mode
 * (AudioManager.MODE_IN_COMMUNICATION) whenever ANY app, WhatsApp included, opens a VoIP call.
 * This service polls that mode and starts/stops a plain microphone recording around it — it never
 * reads, decrypts or touches WhatsApp's own (end-to-end encrypted) call audio or app data. Quality
 * depends on the call being on speaker, since this only has access to what the phone's mic can
 * physically hear, same as every other non-root call recorder on Android.
 */
class CallRecorderService : Service() {
    companion object {
        const val CHANNEL = "callrec"
        const val NOTIF_ID = 777002

        @Volatile
        var isRunning = false
            private set

        /** App-private folder — no storage permission needed on any Android version. */
        fun dir(c: Context): File =
            File(c.getExternalFilesDir(Environment.DIRECTORY_MUSIC), "CallRecordings").apply { mkdirs() }
    }

    private var recorder: MediaRecorder? = null
    private var currentFile: File? = null
    private lateinit var audioManager: AudioManager
    private val handler = Handler(Looper.getMainLooper())
    private var wasInCall = false

    private val poll = object : Runnable {
        override fun run() {
            try {
                val inCall = audioManager.mode == AudioManager.MODE_IN_COMMUNICATION
                if (inCall && !wasInCall) startRecording()
                if (!inCall && wasInCall) stopRecording()
                wasInCall = inCall
            } catch (e: Exception) { }
            handler.postDelayed(this, 700)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // startForeground() for a microphone-type service can throw (Android 14+ refuses it if the
        // system is the one restarting this service in the background, e.g. after START_STICKY
        // brought it back following a process kill, or RECORD_AUDIO was revoked meanwhile) — without
        // this try/catch that exception crashes the whole app, not just this service.
        try {
            startForegroundNotification()
        } catch (e: Exception) {
            isRunning = false
            stopSelf()
            return START_NOT_STICKY
        }
        isRunning = true
        wasInCall = audioManager.mode == AudioManager.MODE_IN_COMMUNICATION
        handler.removeCallbacks(poll)
        handler.post(poll)
        // Not START_STICKY: a system-initiated restart of this service happens with no user action in
        // front of it, which is exactly the case Android 14 may refuse a microphone startForeground()
        // for. The user turns the toggle back on themselves if the process was ever killed.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(poll)
        stopRecording()
        isRunning = false
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL) == null) {
                val ch = NotificationChannel(CHANNEL, "Call recorder", NotificationManager.IMPORTANCE_LOW)
                ch.setSound(null, null)
                nm.createNotificationChannel(ch)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun notification(text: String): Notification {
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        if (Build.VERSION.SDK_INT >= 21) b.setColor(0xFF1B7F5A.toInt())
        return b.setSmallIcon(R.drawable.ic_stat_msbot)
            .setContentTitle("Zanebot call recorder")
            .setContentText(text)
            .setOngoing(true)
            .build()
    }

    private fun startForegroundNotification() {
        val n = notification("Waiting for a call…")
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun startRecording() {
        if (recorder != null) return
        if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return
        var f: File? = null
        try {
            val name = "call_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date()) + ".m4a"
            f = File(dir(this), name)
            val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else @Suppress("DEPRECATION") MediaRecorder()
            r.setAudioSource(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioEncodingBitRate(128000)
            r.setAudioSamplingRate(44100)
            r.setOutputFile(f.absolutePath)
            r.prepare()
            r.start()
            recorder = r
            currentFile = f
            try {
                (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                    .notify(NOTIF_ID, notification("Recording a call…"))
            } catch (e: Exception) { }
        } catch (e: Exception) {
            try { recorder?.release() } catch (e2: Exception) { }
            recorder = null
            f?.delete()
            currentFile = null
        }
    }

    private fun stopRecording() {
        val r = recorder ?: return
        var failed = false
        try { r.stop() } catch (e: Exception) { failed = true }
        try { r.release() } catch (e: Exception) { }
        recorder = null
        // A call under ~1 second (quick decline / false trigger) never produced a usable recording.
        if (failed) currentFile?.delete()
        currentFile = null
        try {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(NOTIF_ID, notification("Waiting for a call…"))
        } catch (e: Exception) { }
    }
}

/** Read-only access to this app's own call-recording files, so they can be opened/shared outside the app. */
class CallRecordingProvider : ContentProvider() {
    override fun onCreate() = true

    private fun file(uri: Uri): File {
        val name = uri.lastPathSegment ?: error("No such file")
        require(!name.contains("/") && !name.contains("..")) { "Bad name" }
        val f = File(CallRecorderService.dir(context!!), name)
        require(f.isFile) { "No such file" }
        return f
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor =
        ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY)

    override fun getType(uri: Uri) = "audio/mp4"

    override fun query(uri: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? {
        val f = file(uri)
        val c = MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE))
        c.addRow(arrayOf<Any>(f.name, f.length()))
        return c
    }

    override fun insert(uri: Uri, v: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0
}
