package com.shamar.videosaver

import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/** Keeps the update download alive while the app is closed and shows the progress notification. */
class UpdateService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = AppUpdater.progressNotification(this)
        if (Build.VERSION.SDK_INT >= 29)
            startForeground(AppUpdater.NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else startForeground(AppUpdater.NOTIF_ID, n)
        return START_NOT_STICKY
    }
}
