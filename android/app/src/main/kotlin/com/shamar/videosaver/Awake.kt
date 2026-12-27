package com.shamar.videosaver

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** What keeps notifications from coming in time: the battery saver, and on some brands a list of apps that may start by themselves. */
object Awake {
    private val PAGES = mapOf(
        "huawei" to listOf("com.huawei.systemmanager/com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity", "com.huawei.systemmanager/com.huawei.systemmanager.optimize.process.ProtectActivity"),
        "honor" to listOf("com.hihonor.systemmanager/com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity", "com.huawei.systemmanager/com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
        "xiaomi" to listOf("com.miui.securitycenter/com.miui.permcenter.autostart.AutoStartManagementActivity"),
        "oppo" to listOf("com.coloros.safecenter/com.coloros.safecenter.startupapp.StartupAppListActivity", "com.oplus.safecenter/com.oplus.safecenter.startupapp.view.StartupAppListActivity"),
        "vivo" to listOf("com.vivo.permissionmanager/com.vivo.permissionmanager.activity.BgStartUpManagerActivity", "com.iqoo.secure/com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
        "infinix" to listOf("com.transsion.phonemaster/com.cyin.himgr.autostart.AutoStartActivity")
    )
    private fun brand() = when (val b = Build.MANUFACTURER.lowercase()) {
        "redmi", "poco" -> "xiaomi"
        "realme", "oneplus" -> "oppo"
        "iqoo" -> "vivo"
        "tecno", "itel" -> "infinix"
        else -> b
    }

    /** battery: the phone may put this app to sleep; start: this brand has a list for apps that start by themselves. */
    fun state(c: Context): Map<String, Boolean> {
        val pm = c.getSystemService(Context.POWER_SERVICE) as PowerManager
        return mapOf("battery" to (Build.VERSION.SDK_INT >= 23 && !pm.isIgnoringBatteryOptimizations(c.packageName)), "start" to (brand() in PAGES))
    }

    @SuppressLint("BatteryLife")
    fun battery(a: Activity) {
        if (Build.VERSION.SDK_INT < 23) return
        try {
            a.startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + a.packageName)))
        } catch (e: Exception) {
            try { a.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) } catch (e: Exception) { }
        }
    }

    fun start(a: Activity) {
        for (p in PAGES[brand()].orEmpty()) try {
            a.startActivity(Intent().setComponent(ComponentName.unflattenFromString(p)))
            return
        } catch (e: Exception) { }
        try { a.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + a.packageName))) } catch (e: Exception) { }
    }
}
