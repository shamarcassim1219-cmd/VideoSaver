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

class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CH, "Downloads", NotificationManager.IMPORTANCE_LOW)
        )
        startForeground(
            ID,
            build(this, "Download started...", true),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        )
        return START_NOT_STICKY
    }

    companion object {
        const val CH = "dl"
        const val ID = 1

        /** [pi] = what a tap does; by default it opens the Downloads screen. */
        fun build(c: Context, text: String, ongoing: Boolean, pi: PendingIntent? = null): Notification {
            val tap = pi ?: PendingIntent.getActivity(
                c, 0,
                Intent(c, DownloadsActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            return Notification.Builder(c, CH)
                .setSmallIcon(if (ongoing) android.R.drawable.stat_sys_download
                              else android.R.drawable.stat_sys_download_done)
                .setContentTitle("VideoSaver")
                .setContentText(text)
                .setContentIntent(tap)
                .setOngoing(ongoing)
                .setAutoCancel(!ongoing)
                .build()
        }
    }
}
