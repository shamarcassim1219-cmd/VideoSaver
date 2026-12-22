package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build

/**
 * Shows download progress as a real Android notification (shade / lock screen), not just the
 * in-app progress bar — so it is visible even if the person switches away from the app. Dart
 * drives this through the "zane/media" channel while a video, cover or photo-post download runs.
 * One fixed id: the app only ever runs one download at a time (Downloads.busy guards that).
 */
object DownloadNotifier {
    private const val CHANNEL = "downloads"
    private const val ID = 777001

    private fun nm(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel(c: Context) {
        if (Build.VERSION.SDK_INT >= 26 && nm(c).getNotificationChannel(CHANNEL) == null) {
            val ch = NotificationChannel(CHANNEL, "Downloads", NotificationManager.IMPORTANCE_LOW)
            ch.setSound(null, null)
            nm(c).createNotificationChannel(ch)
        }
    }

    private fun openAppIntent(c: Context): PendingIntent {
        val i = (c.packageManager.getLaunchIntentForPackage(c.packageName) ?: Intent())
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra("route", "downloads")
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(c, ID, i, flags)
    }

    @Suppress("DEPRECATION")
    private fun builder(c: Context, color: Int): Notification.Builder {
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else Notification.Builder(c)
        if (Build.VERSION.SDK_INT >= 21) b.setColor(color)
        return b.setSmallIcon(R.drawable.ic_stat_msbot)
    }

    /** [pct] 0..100, or -1 for an indeterminate bar (while the link is being opened, before a real % is known). */
    fun progress(c: Context, title: String, pct: Int) {
        ensureChannel(c)
        val n = builder(c, 0xFF1B7F5A.toInt())
            .setContentTitle(title)
            .setContentText(if (pct < 0) "Downloading…" else "Downloading… $pct%")
            .setProgress(100, if (pct < 0) 0 else pct, pct < 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppIntent(c))
            .build()
        try { nm(c).notify(ID, n) } catch (e: SecurityException) { }
    }

    fun done(c: Context, title: String, text: String, uri: String, mime: String) {
        ensureChannel(c)
        val pi = try {
            val open = Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(uri), mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            PendingIntent.getActivity(c, ID, open, flags)
        } catch (e: Exception) { openAppIntent(c) }
        val n = builder(c, 0xFF1B7F5A.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        try { nm(c).notify(ID, n) } catch (e: SecurityException) { }
    }

    fun failed(c: Context, title: String, text: String) {
        ensureChannel(c)
        val n = builder(c, 0xFFC9362B.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openAppIntent(c))
            .setAutoCancel(true)
            .build()
        try { nm(c).notify(ID, n) } catch (e: SecurityException) { }
    }

    fun cancel(c: Context) {
        try { nm(c).cancel(ID) } catch (e: Exception) { }
    }
}
