package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.graphics.Bitmap
import android.graphics.Canvas

class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    // startForeground is called as early as possible (onCreate too): when a download ends within milliseconds,
    // stopService() must not arrive before it ("did not then call startForeground" would stop the whole app)
    private fun goForeground() {
        try {
            val nm = getSystemService(NotificationManager::class.java)
            try { nm.deleteNotificationChannel("dl") } catch (e: Exception) { }
            nm.createNotificationChannel(NotificationChannel(CH, "Downloads", NotificationManager.IMPORTANCE_MIN))
            startForeground(ID, build(this, "Download started...", true), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } catch (e: Exception) { }
    }

    override fun onCreate() { super.onCreate(); goForeground() }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        goForeground()
        return START_NOT_STICKY
    }

    companion object {
        const val CH = "dl_min"
        const val ID = 1

        private var cachedIcon: Bitmap? = null

        /** The real app icon, drawn to a bitmap for the notification. */
        private fun appIcon(c: Context): Bitmap? {
            cachedIcon?.let { return it }
            return try {
                val d = c.packageManager.getApplicationIcon(c.packageName)
                val size = (48 * c.resources.displayMetrics.density).toInt().coerceAtLeast(48)
                val b = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                val cv = Canvas(b)
                d.setBounds(0, 0, size, size)
                d.draw(cv)
                cachedIcon = b
                b
            } catch (e: Exception) {
                null
            }
        }

        /** [pi] = what a tap does; by default it opens the Downloads screen. */
        fun build(c: Context, text: String, ongoing: Boolean, pi: PendingIntent? = null): Notification {
            val tap = pi ?: PendingIntent.getActivity(
                c, 0,
                Intent(c, DownloadsActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            return Notification.Builder(c, CH)
                .setSmallIcon(R.drawable.ic_stat_notify)
                .setLargeIcon(appIcon(c))
                .setContentTitle("VideoSaver")
                .setContentText(text)
                .setContentIntent(tap)
                .setOngoing(ongoing)
                .setAutoCancel(!ongoing)
                .build()
        }
    }
}
