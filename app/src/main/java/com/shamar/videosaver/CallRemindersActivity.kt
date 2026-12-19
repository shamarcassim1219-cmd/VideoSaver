package com.shamar.videosaver

import android.Manifest
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity

/** Add a number and a time. At that time the phone rings and shows "Call now". */
class CallRemindersActivity : DarkUi() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!requireLicense()) return
        setupScreen("Call reminders")
        CallReminders.channel(this)
        show()
    }

    private var resumedOnce = false
    override fun onResume() {
        super.onResume()
        if (resumedOnce) show()   // a reminder dismissed on the alarm screen disappears from this list
        resumedOnce = true
    }

    private fun askPermissions() {
        val need = mutableListOf<String>()
        if (checkSelfPermission(Manifest.permission.CALL_PHONE) != PackageManager.PERMISSION_GRANTED) need.add(Manifest.permission.CALL_PHONE)
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) need.add(Manifest.permission.POST_NOTIFICATIONS)
        if (need.isNotEmpty()) requestPermissions(need.toTypedArray(), 7)
        // exact time: Android 12+ may need this switched on once
        if (Build.VERSION.SDK_INT >= 31) {
            val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            if (!am.canScheduleExactAlarms()) {
                toast("Allow alarms for Vidro so the reminder rings on time")
                try { startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName"))) } catch (e: Exception) { }
            }
        }
    }

    private fun show() {
        content.removeAllViews()
        var at = 0L
        val name = input("Name (optional)")
        val num = input("Number  (071 234 5678)", phone = true)
        val timeBtn = btn("Pick date and time", 1) {}
        timeBtn.setOnClickListener { pickTime(at) { t -> at = t; timeBtn.text = "⏰  " + fmtTime(t) } }

        content.addView(tv("At the time you pick, your phone rings like an alarm and shows a Call now button.", 13f, cSub).apply {
            setPadding(px(6), px(6), px(6), 0)
        }, lp())
        content.addView(section("New reminder"))
        content.addView(card().apply {
            addView(name, lp())
            addView(num, lp(10))
            addView(timeBtn, lp(12))
            addView(btn("Add reminder", 0) {
                val n = cleanNumber(num.text.toString())
                when {
                    n.length !in 9..15 -> { toast("Enter the number"); return@btn }
                    at < System.currentTimeMillis() + 30_000 -> { toast("Pick a time in the future"); return@btn }
                }
                CallReminders.add(this@CallRemindersActivity, name.text.toString().trim(), n, at)
                toast("Reminder set for " + fmtTime(at))
                askPermissions()
                show()
            }, lp(10))
        }, lp())

        content.addView(section("Coming up"))
        val list = CallReminders.all(this).sortedBy { it.at }
        if (list.isEmpty()) content.addView(tv("No reminders.", 14f, cSub).apply { setPadding(px(6), 0, 0, 0) }, lp())
        for (x in list) {
            content.addView(card(14).apply {
                addView(tv(x.name.ifEmpty { "+" + x.number }, 15f, cText, true))
                addView(tv((if (x.name.isNotEmpty()) "+" + x.number + "  •  " else "") + fmtTime(x.at), 13f, cWa).apply { setPadding(0, px(4), 0, 0) })
                addView(tv("Delete", 14f, cRed, true).apply {
                    gravity = Gravity.END
                    setPadding(0, px(8), px(4), 0)
                    setOnClickListener { CallReminders.remove(this@CallRemindersActivity, x.id); show() }
                }, lp())
            }, lp(10))
        }
    }
}
