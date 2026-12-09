package com.shamar.videosaver

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager

/** Hides / shows the home screen icon (the app keeps working; open it with the dial code or from the notification). */
object HideIcon {
    const val CODE = "*#*#8710#*#*"
    private fun alias(c: Context) = ComponentName(c.packageName, "com.shamar.videosaver.Launcher")

    fun isHidden(c: Context): Boolean = try {
        c.packageManager.getComponentEnabledSetting(alias(c)) == PackageManager.COMPONENT_ENABLED_STATE_DISABLED
    } catch (_: Throwable) { false }

    fun set(c: Context, hide: Boolean) {
        try {
            c.packageManager.setComponentEnabledSetting(
                alias(c),
                if (hide) PackageManager.COMPONENT_ENABLED_STATE_DISABLED else PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
        } catch (_: Throwable) {}
    }
}

/** Dialer code *#*#8710#*#* : show the icon again and open the app. */
class SecretCodeReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent?) {
        try {
            HideIcon.set(c, false)
            c.startActivity(Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Throwable) {}
    }
}
