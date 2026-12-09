package com.shamar.videosaver

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONObject

/**
 * One hour before the WhatsApp bot plan (free day or bot key) ends, the phone shows a notification.
 * The alarm is set on this phone from the plan time the server sends, so it works even when the app is closed.
 */
object PlanReminder {
    private const val CH = "plan_reminder"
    private const val ID = 7401
    private const val HOUR = 60 * 60_000L
    private fun prefs(c: Context) = c.getSharedPreferences("plan_reminder", Context.MODE_PRIVATE)

    private fun alarmIntent(c: Context) = PendingIntent.getBroadcast(
        c, ID, Intent(c, PlanReminderReceiver::class.java).setAction("com.shamar.videosaver.PLAN_REMINDER"),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    /** Call with the "plan" object of /api/status. Safe to call on every refresh. */
    fun sync(c: Context, plan: JSONObject?) {
        try {
            val type = plan?.optString("type") ?: ""
            val until = plan?.optLong("until") ?: 0L
            if ((type != "trial" && type != "paid") || until <= 0L) { cancel(c); return }
            val serverNow = plan!!.optLong("now").takeIf { it > 0 } ?: System.currentTimeMillis()
            val untilLocal = until - (serverNow - System.currentTimeMillis())   // server time -> this phone's clock
            prefs(c).edit().putLong("untilSrv", until).putLong("untilLocal", untilLocal).apply()
            schedule(c)
        } catch (e: Exception) { }
    }

    /** Sets (or re-sets) the alarm from the saved plan time. Also used after the phone restarts. */
    fun schedule(c: Context) {
        val p = prefs(c)
        val untilLocal = p.getLong("untilLocal", 0L)
        val untilSrv = p.getLong("untilSrv", 0L)
        val now = System.currentTimeMillis()
        if (untilLocal <= now || p.getLong("notified", 0L) == untilSrv) return
        val at = maxOf(untilLocal - HOUR, now + 3_000)   // less than an hour left already: tell now
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = alarmIntent(c)
        try { am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi) }
        catch (e: Exception) { try { am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi) } catch (e2: Exception) { } }
    }

    fun cancel(c: Context) {
        prefs(c).edit().clear().apply()
        (c.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(alarmIntent(c))
        c.getSystemService(NotificationManager::class.java).cancel(ID)
    }

    fun fire(c: Context) {
        val p = prefs(c)
        val untilLocal = p.getLong("untilLocal", 0L)
        val untilSrv = p.getLong("untilSrv", 0L)
        if (untilLocal <= System.currentTimeMillis() || p.getLong("notified", 0L) == untilSrv) return
        p.edit().putLong("notified", untilSrv).apply()
        val mins = ((untilLocal - System.currentTimeMillis()) / 60_000).coerceAtLeast(1)
        val nm = c.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CH) == null)
            nm.createNotificationChannel(NotificationChannel(CH, "Bot plan reminder", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Tells you before your WhatsApp bot plan ends"
            })
        val open = PendingIntent.getActivity(c, ID,
            Intent(c, BotActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = Notification.Builder(c, CH)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle("Your WhatsApp bot goes offline in about $mins minutes")
            .setContentText("Tap to add a bot key and keep it running.")
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        try { nm.notify(ID, n) } catch (e: SecurityException) { }
    }
}

class PlanReminderReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) { PlanReminder.fire(c) }
}
