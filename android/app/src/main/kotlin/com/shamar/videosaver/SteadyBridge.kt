package com.shamar.videosaver

import android.app.Activity
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** Between the SteadyNet page (steady_page.dart) and the phone. */
object SteadyBridge {
    /** Back in Zonara: the game is over. */
    fun home(a: Activity) {
        val s = Steady.prefs(a)
        if (s.getLong("game", 0L) != 0L) { s.edit().putLong("game", 0L).apply(); SteadyService.me?.again(0) }
    }

    fun call(a: Activity, call: MethodCall, result: MethodChannel.Result) {
        val s = Steady.prefs(a)
        when (call.method) {
            "view" -> result.success(Steady.view(a) + mapOf("sdk" to Build.VERSION.SDK_INT))
            "set" -> {
                val e = s.edit()
                for ((k, v) in (call.arguments as? Map<*, *>) ?: emptyMap<Any, Any>()) when (k) {
                    "speed" -> e.putInt("speed", (v as Number).toInt())
                    "auto", "screen", "pro" -> e.putBoolean(k as String, v == true)
                    "proUntil" -> e.putLong("proUntil", (v as Number).toLong())
                    "address" -> { val t = "$v".trim(); if (t.isNotEmpty() && Steady.target(t) == null) return result.success(false); e.putString("address", t) }
                }
                e.apply()
                if ((call.arguments as? Map<*, *>)?.keys?.any { it == "speed" || it == "screen" || it == "address" } == true) SteadyService.me?.again(0)
                result.success(true)
            }
            "start" -> result.success(Steady.start(a))
            "stop" -> { Steady.stop(a); result.success(true) }
            "refresh" -> {
                if (!Steady.pro(a)) return result.success(false)
                val on = SteadyService.me
                if (on != null) result.success(on.refresh(true))
                else {   // switched off: only this once
                    val t = SteadyTouch.me ?: return result.success(false)
                    t.refresh { }
                    result.success(true)
                }
            }
            "touch" -> {
                val own = ComponentName(a, SteadyTouch::class.java).flattenToString()
                val i = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).putExtra(":settings:fragment_args_key", own).putExtra(":settings:show_fragment_args", Bundle().apply { putString(":settings:fragment_args_key", own) })
                result.success(try { a.startActivity(i); true } catch (_: Exception) { false })
            }
            "info" -> result.success(try { a.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + a.packageName))); true } catch (_: Exception) { false })
            "tile" -> {
                if (Build.VERSION.SDK_INT < 33) return result.success(false)
                a.getSystemService(StatusBarManager::class.java).requestAddTileService(ComponentName(a, SteadyTile::class.java), "SteadyNet", Icon.createWithResource(a, R.drawable.ic_stat_msbot), a.mainExecutor) { n ->
                    if (n == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED || n == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED) s.edit().putBoolean("tile", true).apply()
                }
                result.success(true)
            }
            "games" -> Thread {
                val l = try { games(a) } catch (_: Exception) { emptyList() }
                Handler(Looper.getMainLooper()).post { result.success(l) }
            }.start()
            "play" -> {
                val i = a.packageManager.getLaunchIntentForPackage(call.argument<String>("id") ?: "")
                if (i == null || !Steady.pro(a)) return result.success(false)
                s.edit().putLong("game", System.currentTimeMillis() + 3 * 3600_000L).apply()
                Steady.start(a)
                try { a.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); result.success(true) } catch (_: Exception) { s.edit().putLong("game", 0L).apply(); result.success(false) }
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun games(a: Activity): List<Map<String, Any?>> {
        val pm = a.packageManager
        return pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0).map { it.activityInfo.applicationInfo }.distinctBy { it.packageName }
            .filter { it.packageName != a.packageName && ((Build.VERSION.SDK_INT >= 26 && it.category == ApplicationInfo.CATEGORY_GAME) || it.flags and ApplicationInfo.FLAG_IS_GAME != 0) }
            .take(60).map { mapOf("id" to it.packageName, "name" to pm.getApplicationLabel(it).toString(), "icon" to icon(pm, it)) }.sortedBy { (it["name"] as String).lowercase() }
    }

    private fun icon(pm: PackageManager, x: ApplicationInfo): ByteArray? = try {
        val d = pm.getApplicationIcon(x); val b = Bitmap.createBitmap(120, 120, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, 120, 120); d.draw(Canvas(b))
        ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    } catch (_: Exception) { null }
}
