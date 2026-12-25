package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Shader
import android.os.Build
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Notifications of Zen Chat, like a chat app: name, face, words, photo, Reply and Mark as read.
 * The push from Google carries no words at all: it only wakes the phone, and the words are asked from our own server
 * with a key that was given to this phone while it was logged in (it can read what is new and answer it, nothing else).
 */
object ZenNotify {
    const val CHANNEL = "zen"
    const val TEXT = "zen_text"
    private const val PREFS = "zane"

    @Volatile var appFront = false
    @Volatile var here = ""   // the chat that is open on the screen

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun manager(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    fun idOf(chat: String) = "zen:$chat".hashCode()

    fun setup(c: Context, key: String, device: String, server: String) {
        if (!server.startsWith("https://") || key.isEmpty() || device.isEmpty()) return
        prefs(c).edit().putString("zen_key", key).putString("zen_dev", device).putString("zen_server", server).apply()
        createChannel(c)
    }

    fun hidden(c: Context) = prefs(c).getBoolean("zen_hide", false)
    fun setHidden(c: Context, on: Boolean) = prefs(c).edit().putBoolean("zen_hide", on).apply()

    fun createChannel(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = manager(c)
        if (nm.getNotificationChannel(CHANNEL) == null) nm.createNotificationChannel(NotificationChannel(CHANNEL, "Zen Chat messages", NotificationManager.IMPORTANCE_HIGH))
    }

    fun cancel(c: Context, chat: String) = manager(c).cancel(idOf(chat))

    /** Zen Chat was opened: what is there is seen in the app. */
    fun cancelAll(c: Context) {
        for (chat in prefs(c).getStringSet("zen_shown", emptySet()).orEmpty()) cancel(c, chat)
        prefs(c).edit().remove("zen_shown").apply()
    }

    private fun open(c: Context, path: String, body: JSONObject): HttpURLConnection? {
        val p = prefs(c)
        val key = p.getString("zen_key", null) ?: return null
        val server = p.getString("zen_server", null) ?: return null
        body.put("key", key).put("device", p.getString("zen_dev", "").orEmpty())
        val h = URL("$server/api/zenpush$path").openConnection() as HttpURLConnection
        h.requestMethod = "POST"
        h.connectTimeout = 7000
        h.readTimeout = 7000
        h.instanceFollowRedirects = false
        h.doOutput = true
        h.setRequestProperty("Content-Type", "application/json")
        h.outputStream.use { it.write(body.toString().toByteArray()) }
        return h
    }

    /** true = the server took it. */
    fun send(c: Context, path: String, body: JSONObject): Boolean = try {
        open(c, path, body)?.let { val ok = it.responseCode == 200; it.disconnect(); ok } ?: false
    } catch (e: Exception) { false }

    private fun picture(c: Context, path: String, body: JSONObject, max: Int): Bitmap? = try {
        val h = open(c, path, body)
        if (h == null || h.responseCode != 200) null else {
            val bytes = h.inputStream.use { it.readBytes() }
            h.disconnect()
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
            var s = 1
            while (maxOf(o.outWidth, o.outHeight) / s > max) s *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = s })
        }
    } catch (e: Exception) { null }

    private fun round(b: Bitmap): Bitmap {
        val s = minOf(b.width, b.height)
        val out = Bitmap.createBitmap(s, s, Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.shader = BitmapShader(b, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        Canvas(out).drawCircle(s / 2f, s / 2f, s / 2f, paint)
        return out
    }

    /** The push came: ask what is new and show it. */
    fun refresh(c: Context) {
        val p = prefs(c)
        if (p.getString("zen_key", null) == null) return
        var items: org.json.JSONArray? = null
        try {
            val h = open(c, "", JSONObject()) ?: return
            when (h.responseCode) {
                200 -> items = JSONObject(h.inputStream.use { String(it.readBytes()) }).getJSONArray("items")
                401 -> { p.edit().remove("zen_key").apply(); h.disconnect(); return }   // logged out on this phone
            }
            h.disconnect()
        } catch (e: Exception) { }
        if (items == null) {
            if (!appFront) show(c, JSONObject().put("chat", "").put("title", "Zen Chat"), "New message", true)
            return
        }
        val seen = try { JSONObject(p.getString("zen_seen", "{}")!!) } catch (e: Exception) { JSONObject() }
        val shown = p.getStringSet("zen_shown", emptySet()).orEmpty().toMutableSet()
        val now = mutableSetOf<String>()
        for (i in 0 until items.length()) {
            val x = items.getJSONObject(i)
            val chat = x.optString("chat")
            val at = x.optLong("at")
            now.add(chat)
            if (at <= seen.optLong(chat)) continue
            seen.put(chat, at)
            if (appFront && chat == here) continue
            val lines = x.optJSONArray("lines")
            val text = if (lines == null) "" else (0 until lines.length()).joinToString("\n") { lines.optString(it) }
            show(c, x, text, hidden(c))
            shown.add(chat)
        }
        // read somewhere else in the meantime
        for (chat in shown.toList()) if (chat !in now) { cancel(c, chat); shown.remove(chat) }
        p.edit().putString("zen_seen", seen.toString()).putStringSet("zen_shown", shown).apply()
    }

    private fun builder(c: Context): Notification.Builder {
        createChannel(c)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        return b.setSmallIcon(R.drawable.ic_stat_msbot).setColor(0xFF1B7F5A.toInt())
    }

    fun openIntent(c: Context, chat: String): PendingIntent? {
        val route = when (chat) {
            "" -> "zen"
            "followers", "activity", "zanebot" -> "zen:$chat"
            else -> "zen:chat:$chat"
        }
        val i = (c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return null)
            .putExtra("route", route)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(c, idOf(chat), i, flags)
    }

    private fun show(c: Context, x: JSONObject, text: String, hide: Boolean) {
        val chat = x.optString("chat")
        val line = if (hide) "New message" else text.substringAfterLast('\n')
        val b = builder(c)
            .setContentTitle(x.optString("title"))
            .setContentText(line)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setContentIntent(openIntent(c, chat))
            // a phone that hides private things on its lock screen shows only this
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(builder(c).setContentTitle("Zen Chat").setContentText("New message").build())
        val u = x.optString("u")
        if (!hide && u.isNotEmpty() && x.optInt("pv") > 0) picture(c, "/face", JSONObject().put("u", u), 256)?.let { b.setLargeIcon(round(it)) }
        val mid = x.optString("mid")
        val big = if (!hide && x.optBoolean("photo") && mid.isNotEmpty()) picture(c, "/file", JSONObject().put("chat", chat).put("mid", mid), 1024) else null
        if (big != null) b.setStyle(Notification.BigPictureStyle().bigPicture(big).setSummaryText(line))
        else if (!hide) b.setStyle(Notification.BigTextStyle().bigText(text))

        if (x.optBoolean("reply")) {
            val answer = Intent(c, ZenReplyReceiver::class.java).setAction(ZenReplyReceiver.REPLY)
                .putExtra("chat", chat).putExtra("re", x.optString("re")).putExtra("title", x.optString("title"))
            // the words typed are written into this intent by Android, so it has to be changeable
            val f = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val pi = PendingIntent.getBroadcast(c, idOf(chat), answer, f)
            b.addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?, "Reply", pi)
                .addRemoteInput(RemoteInput.Builder(TEXT).setLabel("Reply").build()).build())
        }
        if (chat.isNotEmpty()) {
            val read = Intent(c, ZenReplyReceiver::class.java).setAction(ZenReplyReceiver.READ).putExtra("chat", chat)
            val f = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            b.addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?, "Mark as read", PendingIntent.getBroadcast(c, idOf(chat), read, f)).build())
        }
        try { manager(c).notify(idOf(chat), b.build()) } catch (e: SecurityException) { }
    }

    /** After an answer from the notification: "You: …" for a moment, or that it did not go. */
    fun answered(c: Context, chat: String, title: String, text: String, ok: Boolean) {
        val b = builder(c)
            .setContentTitle(if (ok) title else "Not sent")
            .setContentText(if (ok) "You: $text" else "Tap to open Zen Chat")
            .setContentIntent(openIntent(c, chat))
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
        if (ok && Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(2500)
        try { manager(c).notify(idOf(chat), b.build()) } catch (e: SecurityException) { }
    }
}

/** "Reply" and "Mark as read" on a Zen Chat notification. */
class ZenReplyReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val chat = i.getStringExtra("chat") ?: return
        val app = c.applicationContext
        val words = RemoteInput.getResultsFromIntent(i)?.getCharSequence(ZenNotify.TEXT)?.toString()?.trim().orEmpty()
        val action = i.action
        val re = i.getStringExtra("re").orEmpty()
        val title = i.getStringExtra("title").orEmpty()
        val pending = goAsync()
        Thread {
            try {
                if (action == REPLY && words.isNotEmpty()) {
                    val body = JSONObject().put("chat", chat).put("text", words)
                    if (re.isNotEmpty()) body.put("re", re)
                    val ok = ZenNotify.send(app, "/reply", body)
                    if (ok) ZenNotify.send(app, "/read", JSONObject().put("chat", chat))
                    ZenNotify.answered(app, chat, title, words, ok)
                } else if (action == READ) {
                    ZenNotify.cancel(app, chat)
                    ZenNotify.send(app, "/read", JSONObject().put("chat", chat))
                }
            } finally {
                pending.finish()
            }
        }.start()
    }

    companion object {
        const val REPLY = "com.shamar.videosaver.ZEN_REPLY"
        const val READ = "com.shamar.videosaver.ZEN_READ"
    }
}
