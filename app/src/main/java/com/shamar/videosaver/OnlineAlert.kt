package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import kotlin.concurrent.thread

/** "X online ආවා" push alerts: token registration + the notification shown when the server pushes one. */
object OnlineAlert {
    private const val CHANNEL = "vidro_online_alert"

    private fun prefs(c: Context) = c.getSharedPreferences("online_alert", Context.MODE_PRIVATE)

    /** Gives the server this phone's FCM token so it can push alerts. Safe to call often. */
    fun registerToken(c: Context) {
        val app = c.applicationContext
        try {
            com.google.firebase.messaging.FirebaseMessaging.getInstance().token.addOnSuccessListener { t ->
                if (t.isNullOrEmpty() || prefs(app).getString("sent", "") == t) return@addOnSuccessListener
                thread {
                    val r = try { Bot.onlineAlertConfig(app, token = t) } catch (_: Exception) { null }
                    if (r != null && r.ok) prefs(app).edit().putString("sent", t).apply()
                }
            }
        } catch (_: Throwable) { }
    }

    /** FCM rotated the token: re-send it, but only for people who already use alerts. */
    fun onNewToken(c: Context) {
        if (!prefs(c).getBoolean("used", false)) return
        prefs(c).edit().remove("sent").apply()
        registerToken(c)
    }

    fun markUsed(c: Context) = prefs(c).edit().putBoolean("used", true).apply()

    fun show(c: Context, name: String, jid: String, at: Long, kind: String = "online", text: String = "") {
        try {
            val nm = c.getSystemService(NotificationManager::class.java)
            if (!nm.areNotificationsEnabled()) return
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Online alerts", NotificationManager.IMPORTANCE_HIGH))
            val chatKind = kind == "typing" || kind == "recording" || kind == "ghost" || kind == "edit"
            val open = (if (chatKind) Intent(c, ChatThreadActivity::class.java).putExtra("jid", jid).putExtra("name", name)
                else Intent(c, LastSeenActivity::class.java)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val id = ((jid + kind).hashCode() and 0x0FFFFFFF) + 41000
            val pi = PendingIntent.getActivity(c, id, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val time = java.text.SimpleDateFormat("hh:mm a", java.util.Locale.US).format(java.util.Date(if (at > 0) at else System.currentTimeMillis()))
            val b = Notification.Builder(c, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_vidro)
                .setColor(0xFF0F9D6E.toInt())
                .setContentTitle(when (kind) {
                    "status" -> "\uD83D\uDCF8 $name posted a status"
                    "photo" -> "\uD83D\uDDBC\uFE0F $name changed their profile photo"
                    "about" -> "\u270D\uFE0F $name changed their about"
                    "typing" -> "\u270D\uFE0F $name is typing\u2026"
                    "recording" -> "\uD83C\uDF99\uFE0F $name is recording a voice message"
                    "ghost" -> if (text == "recording") "\uD83C\uDF99\uFE0F $name started a voice message but sent nothing" else "\u270D\uFE0F $name typed something but sent nothing"
                    "edit" -> "\u270F\uFE0F $name edited a message"
                    else -> "\uD83D\uDFE2 $name online ආවා"
                })
                .setContentText(if (kind == "about" && text.isNotEmpty()) "\"$text\"" else if (kind == "edit" && text.isNotEmpty()) text else if (kind == "online") "Online since $time" else time)
                .setContentIntent(pi)
                .setAutoCancel(true)
                .setWhen(if (at > 0) at else System.currentTimeMillis())
            if (kind == "edit" && text.isNotEmpty()) b.setStyle(Notification.BigTextStyle().bigText(text))
            nm.notify(id, b.build())
        } catch (_: Exception) { }
    }
}
