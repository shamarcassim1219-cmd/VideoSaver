package com.shamar.videosaver

import android.os.Build
import java.io.File

/** Simple checks for a rooted phone or an emulator. Used only to warn / limit; it never touches the device. */
object Integrity {
    fun isRooted(): Boolean {
        if (Build.TAGS?.contains("test-keys") == true) return true
        val paths = listOf(
            "/system/bin/su", "/system/xbin/su", "/sbin/su", "/system/app/Superuser.apk",
            "/system/bin/.ext/.su", "/data/local/xbin/su", "/data/local/bin/su", "/data/local/su",
            "/su/bin/su", "/system/sd/xbin/su", "/system/bin/failsafe/su", "/vendor/bin/su",
            "/data/adb/magisk", "/sbin/.magisk"
        )
        if (paths.any { try { File(it).exists() } catch (e: Exception) { false } }) return true
        return try {
            System.getenv("PATH")?.split(":")?.any { File(it, "su").exists() } == true
        } catch (e: Exception) { false }
    }

    fun isEmulator(): Boolean {
        val fp = Build.FINGERPRINT.lowercase()
        val model = Build.MODEL.lowercase()
        val hw = Build.HARDWARE.lowercase()
        val prod = Build.PRODUCT.lowercase()
        val mfr = Build.MANUFACTURER.lowercase()
        return fp.startsWith("generic") || fp.contains("vbox") || fp.contains("emulator") ||
            model.contains("emulator") || model.contains("android sdk") || model.contains("sdk_gphone") ||
            hw.contains("goldfish") || hw.contains("ranchu") || hw.contains("vbox") ||
            prod.contains("sdk") || prod.contains("emulator") || prod.contains("simulator") ||
            mfr.contains("genymotion") || Build.BOARD.lowercase().contains("unknown") && fp.contains("test-keys")
    }
}
