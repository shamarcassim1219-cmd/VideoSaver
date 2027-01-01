package com.shamar.videosaver

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * Release announcements from the Firebase "updates" topic (data-only messages, same format as the old app):
 *   type=update, code=<versionCode>, name=<versionName>, notes=<text>, force=1|0, url=<optional apk/release page>
 * Shown only when the release is newer than the installed app.
 */
class PushService : FirebaseMessagingService() {

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        subscribe()
        // the phone's own topic too (Help replies, test notification) - a fresh token must rejoin it
        if (enabled(this)) try { FirebaseMessaging.getInstance().subscribeToTopic("dev_" + deviceTopicId(this)) } catch (e: Exception) { }
    }

    override fun onMessageReceived(m: RemoteMessage) {
        if (!enabled(this)) return   // Settings > Notifications is off
        val d = m.data
        if (d["type"] == "zen") {   // Zen Chat: the push has no words, they are asked from our server
            ZenNotify.refresh(applicationContext)
            return
        }
        if (d["type"] == "wa") {   // WhatsApp messages and online alerts: no words in the push either
            WaNotify.refresh(applicationContext)
            return
        }
        if (d["type"] == "notice") {
            // message from Shamar -> Notifications
            val title = d["title"].orEmpty().ifBlank { "Zonara" }
            val body = d["body"].orEmpty()
            val url = d["url"].orEmpty()
            val route = d["open"].orEmpty()
            // a full message opens in the app; its link is on the button there
            val open = if (url.startsWith("http") && route != "note") Intent(Intent.ACTION_VIEW, Uri.parse(url))
            else (packageManager.getLaunchIntentForPackage(packageName) ?: return).putExtra("route", route)
            val support = route == "support"
            show(this, title, body, open, if (support) "support" else CHANNEL_NEWS, if (support) "Replies from Shamzzz team" else "News from Zonara",
                (d["at"]?.takeLast(6)?.toIntOrNull() ?: 0) + 2000, d["img"].orEmpty())
            return
        }
        if (d["type"] != "update") return
        val code = d["code"]?.toIntOrNull() ?: return
        if (code <= versionCode(this)) return
        val name = d["name"].orEmpty()
        val notes = d["notes"].orEmpty().ifBlank { "Tap to get the new version." }
        // tapping opens Zanebot, which shows the update and installs it in the app
        val open = (packageManager.getLaunchIntentForPackage(packageName) ?: Intent(Intent.ACTION_VIEW, Uri.parse(RELEASES_URL)))
            .putExtra("route", "update")
        show(this, "Zonara ${name.ifBlank { "update" }} is ready", notes, open, CHANNEL, "App updates", code)
        UpdateDownloader.checkServer(applicationContext)   // on Wi-Fi it is downloaded right away, without opening the app
    }

    companion object {
        const val TOPIC = "updates"
        const val NEWS_TOPIC = "msbot"
        private const val CHANNEL = "updates"
        private const val CHANNEL_NEWS = "news"
        const val RELEASES_URL = "https://github.com/shamarcassim1219-cmd/VideoSaver/releases/latest"

        private const val PREFS = "zane"
        fun enabled(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean("notif_on", true)

        /** Settings > Notifications: on = join the topics, off = leave them (nothing arrives in the background). */
        fun setEnabled(c: Context, on: Boolean, deviceTopic: String) {
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("notif_on", on).apply()
            if (!on) { WaNotify.clear(c); ZenNotify.cancelAll(c) }
            try {
                val fm = FirebaseMessaging.getInstance()
                for (t in listOf(TOPIC, NEWS_TOPIC, deviceTopic)) if (on) fm.subscribeToTopic(t) else fm.unsubscribeFromTopic(t)
            } catch (e: Exception) { }
        }

        fun subscribe() {
            try {
                FirebaseMessaging.getInstance().subscribeToTopic(TOPIC)
                FirebaseMessaging.getInstance().subscribeToTopic(NEWS_TOPIC)
            } catch (e: Exception) { }
        }

        /** Same formula as MainActivity.deviceId (the server's "dev_<id>" topic). */
        fun deviceTopicId(c: Context): String {
            val id = android.provider.Settings.Secure.getString(c.contentResolver, android.provider.Settings.Secure.ANDROID_ID) ?: "unknown"
            val h = java.security.MessageDigest.getInstance("SHA-256").digest((id + c.packageName).toByteArray())
            return h.joinToString("") { "%02x".format(it) }.substring(0, 32)
        }

        /** Create the channels at start-up so they show in the phone's notification settings and a notification never waits on them. */
        fun createChannels(c: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            ZenNotify.createChannel(c)
            WaNotify.createChannels(c)
            val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            for ((id, name) in listOf(CHANNEL to "App updates", CHANNEL_NEWS to "News from Zonara", "support" to "Replies from Shamzzz team")) {
                if (nm.getNotificationChannel(id) == null) nm.createNotificationChannel(NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH))
            }
        }

        fun versionCode(c: Context): Int = try {
            val pi = c.packageManager.getPackageInfo(c.packageName, 0)
            if (Build.VERSION.SDK_INT >= 28) pi.longVersionCode.toInt() else @Suppress("DEPRECATION") pi.versionCode
        } catch (e: Exception) { 0 }

        fun show(c: Context, title: String, text: String, intent: Intent, channel: String, channelName: String, id: Int, img: String = "") {
            val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(channel) == null) {
                nm.createNotificationChannel(NotificationChannel(channel, channelName, NotificationManager.IMPORTANCE_HIGH))
            }
            val open = intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getActivity(c, id, open, flags)
            @Suppress("DEPRECATION")
            val b = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(c, channel)
            else android.app.Notification.Builder(c).setPriority(android.app.Notification.PRIORITY_HIGH)
            if (Build.VERSION.SDK_INT >= 21) b.setColor(0xFF9C7E55.toInt())
            val b2 = b.setSmallIcon(R.drawable.ic_stat_msbot)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(pi)
                .setAutoCancel(true)
            val pic = if (img.startsWith("http")) bitmap(img) else null
            if (pic != null) b2.setStyle(android.app.Notification.BigPictureStyle().bigPicture(pic).setSummaryText(text)).setLargeIcon(pic)
            else b2.setStyle(android.app.Notification.BigTextStyle().bigText(text))
            try { nm.notify(id, b2.build()) } catch (e: SecurityException) { }
        }

        /** Downloads a picture for a notification (a few seconds at most); null when it cannot. */
        private fun bitmap(url: String): android.graphics.Bitmap? = try {
            val cx = (java.net.URL(url).openConnection() as java.net.HttpURLConnection)
            cx.connectTimeout = 8000; cx.readTimeout = 8000; cx.instanceFollowRedirects = true
            cx.inputStream.use { android.graphics.BitmapFactory.decodeStream(it) }
        } catch (e: Exception) { null }
    }
}
