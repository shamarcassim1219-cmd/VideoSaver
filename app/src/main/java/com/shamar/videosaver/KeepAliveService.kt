package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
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
            build(this, "බාගැනීම ආරම්භ විය...", true),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        )
        return START_NOT_STICKY
    }

    companion object {
        const val CH = "dl"
        const val ID = 1

        fun build(c: Context, text: String, ongoing: Boolean): Notification =
            Notification.Builder(c, CH)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle("VideoSaver")
                .setContentText(text)
                .setOngoing(ongoing)
                .setAutoCancel(!ongoing)
                .build()
    }
}
