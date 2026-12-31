package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.RemoteInput
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.drawable.Icon
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Notifications of WhatsApp messages and online alerts: name, photo, words, Reply and Mark as read, one per chat.
 * The push from Google has no words: it only wakes the phone, which then asks our own server what is new, with a key that was given
 * to this phone while it was logged in.
 */
object WaNotify {
    const val TEXT = "wa_text"
    private const val PREFS = "zane"
    private const val GROUP = "wa"
    private const val COLOR = 0xFF9C7E55.toInt()
    private val CHANNELS = listOf("wa_msg" to "Messages", "wa_grp" to "Groups", "wa_onl" to "Online alerts")

    @Volatile var here = ""   // the chat that is open on the screen

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun manager(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    fun idOf(chat: String) = "wa:$chat".hashCode()

    /** number -> key. An older build kept one of them only. */
    private fun keys(c: Context): JSONObject {
        val p = prefs(c)
        val o = try { JSONObject(p.getString("wa_keys", "{}")!!) } catch (e: Exception) { JSONObject() }
        val key = p.getString("wa_key", null)
        val n = p.getString("wa_n", "").orEmpty()
        if (key != null) {
            if (n.isNotEmpty()) o.put(n, key)
            p.edit().putString("wa_keys", o.toString()).putString("wa_cur", n).remove("wa_key").remove("wa_n").remove("wa_seen").apply()
        }
        return o
    }

    private fun idOfChat(n: String, chat: String) = "$n|$chat"

    /**
     * No number = this phone gets none of them any more (logged out, or switched off). A number with an empty key = that account
     * only. The number told last is the one on the screen.
     */
    @Synchronized fun setup(c: Context, number: String, key: String, device: String, server: String) {
        val all = keys(c)
        if (number.isNotEmpty() && key.isNotEmpty() && device.isNotEmpty() && server.startsWith("https://")) {
            all.put(number, key)
            prefs(c).edit().putString("wa_keys", all.toString()).putString("wa_cur", number).putString("wa_dev", device).putString("wa_server", server).apply()
            createChannels(c)
            look(c)
            return
        }
        if (number.isNotEmpty()) drop(c, number)
        if (number.isEmpty() || keys(c).length() == 0) {
            clear(c)
            prefs(c).edit().remove("wa_keys").remove("wa_cur").remove("wa_seen").apply()
            jobs(c).cancel(SOON); jobs(c).cancel(LOOK)
        }
    }

    /** One account leaves this phone: its key and what stands there for it. */
    private fun drop(c: Context, number: String) {
        val all = keys(c)
        all.remove(number)
        prefs(c).edit().putString("wa_keys", all.toString()).apply()
        for (id in shown(c)) if (id.startsWith("$number|")) cancel(c, id)
    }

    /** Is there a key for this number? The server can take it away (logged out on this phone); the app then asks for a new one. */
    fun has(c: Context, number: String) = keys(c).has(number)

    /** The chat on the screen belongs to the account on the screen. */
    fun open(c: Context, chat: String) {
        here = chat
        if (chat.isNotEmpty()) cancel(c, idOfChat(prefs(c).getString("wa_cur", "").orEmpty(), chat))
    }

    fun createChannels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = manager(c)
        for ((id, name) in CHANNELS) if (nm.getNotificationChannel(id) == null) nm.createNotificationChannel(NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH))
    }

    private const val SOON = 7301
    private const val LOOK = 7302
    private fun jobs(c: Context) = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler

    /** Our server could not be reached: Android starts this again as soon as the phone has internet. */
    private fun soon(c: Context) {
        try {
            val b = JobInfo.Builder(SOON, ComponentName(c, WaJob::class.java)).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setBackoffCriteria(10_000, JobInfo.BACKOFF_POLICY_LINEAR)
            if (Build.VERSION.SDK_INT >= 31) b.setExpedited(true) else b.setMinimumLatency(1000)
            jobs(c).schedule(b.build())
        } catch (e: Exception) { android.util.Log.w("ZonaraPush", "no second try", e) }
    }

    /** A look now and then, for a push that got lost on its way. */
    private fun look(c: Context) {
        try {
            if (jobs(c).allPendingJobs.any { it.id == LOOK }) return
            jobs(c).schedule(JobInfo.Builder(LOOK, ComponentName(c, WaJob::class.java)).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPeriodic(15 * 60_000L).build())
        } catch (e: Exception) { }
    }

    private fun shown(c: Context) = prefs(c).getStringSet("wa_shown", emptySet()).orEmpty().toMutableSet()

    @Synchronized fun cancel(c: Context, chat: String) {
        val s = shown(c)
        manager(c).cancel(idOf(chat))
        if (s.remove(chat)) prefs(c).edit().putStringSet("wa_shown", s).apply()
        if (s.isEmpty()) manager(c).cancel(idOf(""))
    }

    @Synchronized fun clear(c: Context) {
        for (chat in shown(c)) manager(c).cancel(idOf(chat))
        manager(c).cancel(idOf(""))
        prefs(c).edit().remove("wa_shown").apply()
    }

    private fun open(c: Context, n: String, path: String, body: JSONObject): HttpURLConnection? {
        val p = prefs(c)
        val key = keys(c).optString(n).ifEmpty { return null }
        val server = p.getString("wa_server", null) ?: return null
        body.put("key", key).put("n", n).put("device", p.getString("wa_dev", "").orEmpty())
        val h = URL("$server/api/wapush$path").openConnection() as HttpURLConnection
        h.requestMethod = "POST"
        h.connectTimeout = 7000
        h.readTimeout = 9000
        h.instanceFollowRedirects = false
        h.doOutput = true
        h.setRequestProperty("Content-Type", "application/json")
        h.outputStream.use { it.write(body.toString().toByteArray()) }
        return h
    }

    /** true = the server took it. */
    fun send(c: Context, n: String, path: String, body: JSONObject): Boolean {
        // with a name the server takes the same words only once, so they can be sent again when no answer came
        body.put("cid", java.util.UUID.randomUUID().toString())
        for (i in 0..2) {
            try {
                val h = open(c, n, path, body) ?: return false
                val code = h.responseCode
                if (h.getHeaderField("X-Once") == "1") prefs(c).edit().putBoolean("wa_once", true).apply()
                h.disconnect()
                if (code < 500) return code == 200
            } catch (e: Exception) { }
            if (!prefs(c).getBoolean("wa_once", false)) return false
            try { Thread.sleep(1200L * (i + 1)) } catch (e: InterruptedException) { return false }
        }
        return false
    }

    private fun photo(c: Context, n: String, chat: String): Bitmap? = try {
        val h = open(c, n, "/face", JSONObject().put("chat", chat))
        if (h == null || h.responseCode != 200) null else {
            val bytes = h.inputStream.use { it.readBytes() }
            h.disconnect()
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
            var s = 1
            while (minOf(o.outWidth, o.outHeight) / (s * 2) >= 192) s *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = s })?.let { round(it) }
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

    private fun ask(c: Context, n: String): JSONArray? {
        val h = open(c, n, "", JSONObject()) ?: return null
        try {
            return when (h.responseCode) {
                200 -> JSONObject(h.inputStream.use { String(it.readBytes()) }).getJSONArray("items")
                401 -> { setup(c, n, "", "", ""); null }   // logged out on this phone
                else -> null
            }
        } finally { h.disconnect() }
    }

    /** The push came: ask every account what is new, show it, and take away what was read somewhere else. false = the server was not reached. */
    @Synchronized fun refresh(c: Context, job: Boolean = false): Boolean {
        val p = prefs(c)
        if (keys(c).length() == 0 || !PushService.enabled(c)) return true
        var reached = true
        for (n in keys(c).keys().asSequence().toList()) {
            var items = try { ask(c, n) } catch (e: Exception) { null }
            if (items == null && keys(c).has(n)) {
                try { Thread.sleep(1500) } catch (e: InterruptedException) { return false }
                items = try { ask(c, n) } catch (e: Exception) { null }
            }
            if (items == null) {
                if (keys(c).has(n)) reached = false
                continue
            }
            apply(c, n, items)
        }
        if (!reached && !job) soon(c)
        return reached
    }

    private fun apply(c: Context, n: String, items: JSONArray) {
        val p = prefs(c)
        val old = try { JSONObject(p.getString("wa_seen", "{}")!!) } catch (e: Exception) { JSONObject() }
        val seen = JSONObject()
        for (id in old.keys()) if (!id.startsWith("$n|")) seen.put(id, old.optLong(id))
        val shown = shown(c)
        val now = mutableSetOf<String>()
        val faces = mutableListOf<JSONObject>()
        val cur = p.getString("wa_cur", "").orEmpty()
        for (i in 0 until items.length()) {
            val x = items.getJSONObject(i).put("n_", n)
            val chat = x.optString("chat")
            val id = idOfChat(n, chat)
            val at = x.optLong("at")
            now.add(id)
            seen.put(id, maxOf(at, old.optLong(id)))
            if (at <= old.optLong(id)) continue
            if (ZenNotify.appFront && chat == here && n == cur) continue
            // the words first, at once; a photo that is not on the phone yet comes a moment later
            val pic = kept(c, x)
            show(c, x, pic, false)
            if (pic == null && x.optBoolean("face")) faces.add(x)
            shown.add(id)
        }
        for (id in shown.toList()) if (id.startsWith("$n|") && id !in now) { manager(c).cancel(idOf(id)); shown.remove(id) }
        p.edit().putString("wa_seen", seen.toString()).putStringSet("wa_shown", shown).apply()
        if (shown.isEmpty()) manager(c).cancel(idOf("")) else summary(c, shown.size)
        for (x in faces) face(c, n, x)?.let { if (Build.VERSION.SDK_INT < 23 || manager(c).activeNotifications.any { a -> a.id == idOf(idOfChat(n, x.optString("chat"))) }) show(c, x, it, true) }
    }

    private fun file(c: Context, x: JSONObject) = File(File(c.cacheDir, "wa_faces").apply { mkdirs() }, Integer.toHexString(x.optString("jid", x.optString("chat")).hashCode()) + ".png")

    /** The photo as it was, for some days. */
    private fun kept(c: Context, x: JSONObject): Bitmap? = try {
        val f = file(c, x)
        if (x.optBoolean("face") && f.isFile && System.currentTimeMillis() - f.lastModified() < 3 * 86400_000L) BitmapFactory.decodeFile(f.path) else null
    } catch (e: Exception) { null }

    private fun face(c: Context, n: String, x: JSONObject): Bitmap? = photo(c, n, x.optString("jid", x.optString("chat")))?.also { b ->
        try { file(c, x).outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 90, it) } } catch (e: Exception) { }
    }

    private fun builder(c: Context, channel: String): Notification.Builder {
        createChannels(c)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, channel) else Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        return b.setSmallIcon(R.drawable.ic_stat_msbot).setColor(COLOR)
    }

    /** All chats fold into one line when there are many. */
    private fun summary(c: Context, n: Int) {
        if (Build.VERSION.SDK_INT < 24) return
        val b = builder(c, "wa_msg").setContentTitle("Zonara").setContentText(if (n == 1) "1 chat" else "$n chats")
            .setGroup(GROUP).setGroupSummary(true).setAutoCancel(true).setOnlyAlertOnce(true).setContentIntent(openIntent(c, ""))
        if (Build.VERSION.SDK_INT >= 26) b.setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
        put(c, "", b.build())
    }

    private fun put(c: Context, chat: String, n: Notification) { try { manager(c).notify(idOf(chat), n) } catch (e: SecurityException) { } }

    private fun openIntent(c: Context, chat: String): PendingIntent? {
        val i = (c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return null)
            .putExtra("route", if (chat.isEmpty()) "chats" else "wa:chat:$chat")   // chat: "number|chat"
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(c, idOf(chat), i, PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0))
    }

    private fun show(c: Context, x: JSONObject, pic: Bitmap?, calm: Boolean) {
        val chat = x.optString("chat")
        val title = x.optString("title")
        val group = x.optBoolean("group")
        val alert = x.optBoolean("alert")
        val jid = x.optString("jid", chat)
        val acc = x.optString("n_")
        val id = idOfChat(acc, chat)
        val msgs = x.optJSONArray("msgs") ?: return
        if (msgs.length() == 0) return
        val last = msgs.getJSONObject(msgs.length() - 1)
        val channel = if (alert) "wa_onl" else if (group) "wa_grp" else "wa_msg"
        val said = { m: JSONObject -> (if (group && m.optString("who").isNotEmpty()) m.optString("who") + ": " else "") + m.optString("text") }
        val b = builder(c, channel)
            .setContentTitle(title)
            .setContentText(said(last))
            .setWhen(last.optLong("at")).setShowWhen(true)
            .setAutoCancel(true)
            .setOnlyAlertOnce(calm)   // the same again with its photo: no second sound
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setContentIntent(openIntent(c, idOfChat(acc, jid)))
            // a phone that hides private things on its lock screen shows only this
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(builder(c, channel).setContentTitle("Zonara").setContentText(if (alert) "Online alert" else "New message").build())
        if (Build.VERSION.SDK_INT >= 24) b.setGroup(GROUP)
        if (Build.VERSION.SDK_INT >= 26) b.setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
        if (keys(c).length() > 1) b.setSubText("+$acc")   // which of the accounts
        if (pic != null) b.setLargeIcon(pic)
        val n = x.optInt("n")
        if (n > 1) b.setNumber(n)
        if (!alert) {
            if (Build.VERSION.SDK_INT >= 28) {
                val st = Notification.MessagingStyle(Person.Builder().setName("You").build())
                if (group) st.setConversationTitle(title).setGroupConversation(true)
                for (i in 0 until msgs.length()) {
                    val m = msgs.getJSONObject(i)
                    val who = Person.Builder().setName((if (group) m.optString("who") else title).ifBlank { title })
                    if (pic != null && !group) who.setIcon(Icon.createWithBitmap(pic))
                    st.addMessage(m.optString("text"), m.optLong("at"), who.build())
                }
                b.setStyle(st)
            } else b.setStyle(Notification.BigTextStyle().bigText((0 until msgs.length()).joinToString("\n") { said(msgs.getJSONObject(it)) }))
        }
        if (x.optBoolean("reply") && Build.VERSION.SDK_INT >= 24) {
            // the words typed are written into this intent by Android, so it has to be changeable
            val f = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val pi = PendingIntent.getBroadcast(c, idOf(id), Intent(c, WaReplyReceiver::class.java).setAction(WaReplyReceiver.REPLY).putExtra("n", acc).putExtra("chat", chat).putExtra("jid", jid).putExtra("title", title), f)
            b.addAction(Notification.Action.Builder(null as Icon?, "Reply", pi).addRemoteInput(RemoteInput.Builder(TEXT).setLabel("Reply").build()).build())
        }
        if (!alert && Build.VERSION.SDK_INT >= 23) {
            val pi = PendingIntent.getBroadcast(c, idOf(id), Intent(c, WaReplyReceiver::class.java).setAction(WaReplyReceiver.READ).putExtra("n", acc).putExtra("chat", chat), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            b.addAction(Notification.Action.Builder(null as Icon?, "Mark as read", pi).build())
        }
        put(c, id, b.build())
    }

    /** After an answer from the notification: "You: …" for a moment, or that it did not go. */
    fun answered(c: Context, n: String, chat: String, jid: String, title: String, text: String, ok: Boolean) {
        val b = builder(c, "wa_msg")
            .setContentTitle(if (ok) title else "Not sent")
            .setContentText(if (ok) "You: $text" else text)   // the words are not lost
            .setContentIntent(openIntent(c, idOfChat(n, jid)))
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
        if (Build.VERSION.SDK_INT >= 24) b.setGroup(GROUP)
        if (ok && Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(2500)
        put(c, idOfChat(n, chat), b.build())
    }
}

/** Asks our server again when there is internet, and from time to time. */
class WaJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        Thread {
            var ok = false
            // Android may let the next start of a job wait for many minutes: this one stays and tries for two
            for (i in 0 until 24) {
                ok = try { WaNotify.refresh(applicationContext, true) } catch (e: Exception) { true }
                if (ok || stopped) break
                try { Thread.sleep(5000) } catch (e: InterruptedException) { break }
            }
            if (!stopped) jobFinished(p, !ok)
        }.start()
        return true
    }
    @Volatile private var stopped = false
    override fun onStopJob(p: JobParameters): Boolean { stopped = true; return true }
}

/** "Reply" and "Mark as read" on the notification of a chat. */
class WaReplyReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val chat = i.getStringExtra("chat") ?: return
        val app = c.applicationContext
        val n = i.getStringExtra("n") ?: return
        val words = RemoteInput.getResultsFromIntent(i)?.getCharSequence(WaNotify.TEXT)?.toString()?.trim().orEmpty()
        val action = i.action
        val title = i.getStringExtra("title").orEmpty()
        val pending = goAsync()
        Thread {
            try {
                if (action == REPLY && words.isNotEmpty()) {
                    val ok = WaNotify.send(app, n, "/reply", JSONObject().put("chat", chat).put("text", words))
                    WaNotify.answered(app, n, chat, i.getStringExtra("jid") ?: chat, title, words, ok)
                } else if (action == READ) {
                    WaNotify.cancel(app, "$n|$chat")
                    WaNotify.send(app, n, "/read", JSONObject().put("chat", chat))
                }
            } finally {
                pending.finish()
            }
        }.start()
    }

    companion object {
        const val REPLY = "com.shamar.videosaver.WA_REPLY"
        const val READ = "com.shamar.videosaver.WA_READ"
    }
}
