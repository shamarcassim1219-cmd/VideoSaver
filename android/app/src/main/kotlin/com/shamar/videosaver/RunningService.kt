package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * The "Zanebot is running" notification. It only says the app is running and for how long (the system
 * clock on the notification counts the time by itself, so this service does no work and uses no battery).
 * It never says where the bot runs (phone or VPS): that is for the admin only.
 * It also keeps the app process in the foreground so Android is less likely to stop it.
 */
class RunningService : Service() {
    companion object {
        const val CHANNEL = "running"
        const val NOTIF_ID = 777003
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        private const val PREFS = "running_service"

        @Volatile
        var isRunning = false
            private set

        fun start(c: Context, title: String, text: String) {
            val i = Intent(c, RunningService::class.java).putExtra(EXTRA_TITLE, title).putExtra(EXTRA_TEXT, text)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        }

        fun stop(c: Context) {
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove("since").apply()
            c.stopService(Intent(c, RunningService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        // keep the title/text so Android can restart the service (START_STICKY gives a null intent)
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: prefs.getString(EXTRA_TITLE, null) ?: "Zanebot"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: prefs.getString(EXTRA_TEXT, null) ?: "Running"
        // the clock starts when the service first starts and keeps counting across restarts of this service
        var since = prefs.getLong("since", 0L)
        if (since == 0L) since = System.currentTimeMillis()
        prefs.edit().putString(EXTRA_TITLE, title).putString(EXTRA_TEXT, text).putLong("since", since).apply()

        ensureChannel()
        val n = buildNotification(title, text, since)
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(NOTIF_ID, n)
            }
            isRunning = true
        } catch (e: Exception) {
            // Android refused (for example the app is not allowed to start it right now): stop quietly, the app keeps working
            isRunning = false
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL) == null) {
            val ch = NotificationChannel(CHANNEL, "Running", NotificationManager.IMPORTANCE_LOW)
            ch.setShowBadge(false)
            nm.createNotificationChannel(ch)
        }
    }

    private fun buildNotification(title: String, text: String, since: Long): Notification {
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(this)
        return b.setSmallIcon(R.drawable.ic_stat_msbot)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setWhen(since)
            .setUsesChronometer(true) // shows how long it has been running, counted by the system
            .build()
    }
}
