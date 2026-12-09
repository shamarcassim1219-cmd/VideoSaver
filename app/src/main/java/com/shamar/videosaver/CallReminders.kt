package com.shamar.videosaver

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.LinearLayout
import org.json.JSONArray
import org.json.JSONObject

/** Call reminders: at the chosen time the phone rings like an alarm and shows "Call now". Saved on this phone only. */
object CallReminders {
    const val CH = "call_reminders"
    class Item(val id: Int, val name: String, val number: String, val at: Long)

    private fun prefs(c: Context) = c.getSharedPreferences("call_reminders", Context.MODE_PRIVATE)

    fun all(c: Context): List<Item> = try {
        val a = JSONArray(prefs(c).getString("list", "[]"))
        val every = (0 until a.length()).map { a.getJSONObject(it) }.map { Item(it.getInt("id"), it.optString("name"), it.getString("number"), it.getLong("at")) }
        // a reminder that rang more than 30 minutes ago is done: it does not stay in the list
        val keep = every.filter { it.at > System.currentTimeMillis() - 30 * 60_000 }
        if (keep.size != every.size) store(c, keep)
        keep
    } catch (e: Exception) { emptyList() }

    private fun store(c: Context, list: List<Item>) {
        val a = JSONArray()
        list.forEach { a.put(JSONObject().put("id", it.id).put("name", it.name).put("number", it.number).put("at", it.at)) }
        prefs(c).edit().putString("list", a.toString()).apply()
    }

    fun find(c: Context, id: Int) = all(c).firstOrNull { it.id == id }

    fun add(c: Context, name: String, number: String, at: Long): Item {
        val item = Item((System.currentTimeMillis() % 1_000_000_000).toInt(), name, number, at)
        store(c, all(c) + item)
        schedule(c, item)
        return item
    }

    fun remove(c: Context, id: Int) {
        store(c, all(c).filter { it.id != id })
        (c.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(alarmIntent(c, id))
        c.getSystemService(NotificationManager::class.java).cancel(id)
    }

    private fun alarmIntent(c: Context, id: Int) = PendingIntent.getBroadcast(
        c, id, Intent(c, CallReminderReceiver::class.java).setAction("com.shamar.videosaver.CALL_REMINDER").putExtra("id", id),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    fun schedule(c: Context, item: Item) {
        if (item.at < System.currentTimeMillis() - 60_000) return
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = alarmIntent(c, item.id)
        try {
            val show = PendingIntent.getActivity(c, item.id, Intent(c, CallRemindersActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
            am.setAlarmClock(AlarmManager.AlarmClockInfo(item.at, show), pi)
        } catch (e: Exception) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, item.at, pi)
        }
    }

    fun rescheduleAll(c: Context) {
        val now = System.currentTimeMillis()
        all(c).forEach { if (it.at > now - 60_000) schedule(c, it) }
    }

    /** Calls straight away when the Phone permission was given, otherwise opens the dialer with the number. */
    fun callIntent(c: Context, number: String): Intent {
        val direct = c.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
        return Intent(if (direct) Intent.ACTION_CALL else Intent.ACTION_DIAL, Uri.parse("tel:+$number"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    fun channel(c: Context) {
        val nm = c.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CH) != null) return
        nm.createNotificationChannel(NotificationChannel(CH, "Call reminders", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Rings when it is time to call someone"
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 400, 600, 400, 600)
        })
    }

    fun notifyNow(c: Context, item: Item) {
        channel(c)
        val who = item.name.ifEmpty { "+" + item.number }
        val full = PendingIntent.getActivity(c, item.id,
            Intent(c, CallAlarmActivity::class.java).putExtra("id", item.id).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val call = PendingIntent.getActivity(c, item.id + 1, callIntent(c, item.number), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = Notification.Builder(c, CH)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle("Time to call $who")
            .setContentText("+" + item.number)
            .setCategory(Notification.CATEGORY_ALARM)
            .setContentIntent(full)
            .setFullScreenIntent(full, true)
            .setAutoCancel(true)
            // swiping the notification away clears the reminder too
            .setDeleteIntent(PendingIntent.getBroadcast(c, item.id + 2,
                Intent(c, CallReminderReceiver::class.java).setAction("com.shamar.videosaver.CALL_DISMISS").putExtra("id", item.id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .addAction(Notification.Action.Builder(null, "Call now", call).build())
            .build()
        try { c.getSystemService(NotificationManager::class.java).notify(item.id, n) } catch (e: SecurityException) { }
    }
}

/** Fires at the reminder time, and puts the alarms back after the phone restarts. */
class CallReminderReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        when (i.action) {
            Intent.ACTION_BOOT_COMPLETED, "android.intent.action.MY_PACKAGE_REPLACED" -> { CallReminders.rescheduleAll(c); PlanReminder.schedule(c) }
            "com.shamar.videosaver.CALL_DISMISS" -> CallReminders.remove(c, i.getIntExtra("id", -1))
            else -> {
                val item = CallReminders.find(c, i.getIntExtra("id", -1)) ?: return
                CallReminders.notifyNow(c, item)
                try {
                    c.startActivity(Intent(c, CallAlarmActivity::class.java).putExtra("id", item.id)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
                } catch (e: Exception) { }   // Android may block it; the notification still rings
            }
        }
    }
}

/** Full-screen "Time to call" page, also over the lock screen. */
class CallAlarmActivity : DarkUi() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        else @Suppress("DEPRECATION") window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = cBg; window.navigationBarColor = cBg

        val id = intent.getIntExtra("id", -1)
        val item = CallReminders.find(this, id)
        if (item == null) { finish(); return }
        val who = item.name.ifEmpty { "+" + item.number }

        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(cBg)
            setPadding(px(28), px(28), px(28), px(28))
            addView(tv("📞", 64f, cText).apply { gravity = Gravity.CENTER }, lp())
            addView(tv("Time to call", 16f, cSub).apply { gravity = Gravity.CENTER }, lp(18))
            addView(tv(who, 28f, cText, true).apply { gravity = Gravity.CENTER }, lp(6))
            if (item.name.isNotEmpty()) addView(tv("+" + item.number, 15f, cSub).apply { gravity = Gravity.CENTER }, lp(4))
            addView(btn("Call now", 0) {
                done(id)
                try { startActivity(CallReminders.callIntent(this@CallAlarmActivity, item.number)) } catch (e: Exception) { toast("Could not start the call") }
                finish()
            }.apply { textSize = 18f; setPadding(px(14), px(18), px(14), px(18)) }, lp(44))
            addView(btn("WhatsApp call", 1) {
                done(id)
                try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/${item.number}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (e: Exception) { toast("WhatsApp isn't installed") }
                finish()
            }, lp(12))
            addView(btn("Dismiss", 1) { done(id); finish() }.apply { setTextColor(Color.parseColor("#8E8E93")) }, lp(12))
        })
    }

    private fun done(id: Int) = CallReminders.remove(this, id)
}
