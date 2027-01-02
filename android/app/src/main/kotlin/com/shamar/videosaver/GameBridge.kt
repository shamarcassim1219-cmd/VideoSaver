package com.shamar.videosaver

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.net.InetSocketAddress
import java.net.Socket

/** Between the pages of Game Mode (game_page.dart) and the phone. */
object GameBridge {
    private val main = Handler(Looper.getMainLooper())

    fun call(a: Activity, call: MethodCall, result: MethodChannel.Result) {
        fun go(i: Intent) = try { a.startActivity(i); true } catch (_: Exception) { false }
        when (call.method) {
            "view" -> {
                val b = a.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)); val m = android.app.ActivityManager.MemoryInfo(); (a.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager).getMemoryInfo(m)
                val st = GameAccess.state(a); if (st == "ready") GameAccess.connect(a)
                result.success(mapOf("temp" to (b?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0, "battery" to (b?.let { it.getIntExtra(BatteryManager.EXTRA_LEVEL, 0) * 100 / it.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1) } ?: 0), "free" to m.availMem / 1048576, "total" to m.totalMem / 1048576,
                    "overlay" to Settings.canDrawOverlays(a), "shizuku" to st, "connected" to GameAccess.ready, "sdk" to Build.VERSION.SDK_INT, "dev" to (Settings.Global.getInt(a.contentResolver, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1), "wireless" to (Settings.Global.getInt(a.contentResolver, "adb_wifi_enabled", 0) == 1),
                    "wifi" to nets(a, android.net.NetworkCapabilities.TRANSPORT_WIFI), "vpn" to nets(a, android.net.NetworkCapabilities.TRANSPORT_VPN), "brand" to Build.MANUFACTURER.lowercase(),
                    "on" to (GameService.me?.game ?: ""), "set" to GameStore.all(a), "sessions" to GameStore.sessions(a)))
            }
            "lang" -> { GameStore.prefs(a).edit().putString("lang", call.argument<String>("lang") ?: "en").apply(); result.success(true) }
            "set" -> { for ((k, v) in (call.arguments as? Map<*, *>) ?: emptyMap<Any, Any>()) GameStore.set(a, "$k", v); GameService.me?.ruled(); result.success(true) }
            "rules" -> { GameStore.prefs(a).edit().putString("rules", call.argument<String>("rules") ?: "{}").apply(); GameService.me?.ruled(); result.success(true) }
            "stay" -> { call.argument<List<String>>("ids")?.let { GameStore.stay(a, it) }; result.success(GameStore.stay(a)) }
            "ping" -> Thread { var best = -1; for (h in listOf("1.1.1.1", "8.8.8.8")) try { Socket().use { s -> val t = System.nanoTime(); s.connect(InetSocketAddress(h, 443), 2500); val ms = ((System.nanoTime() - t) / 1_000_000).toInt().coerceAtLeast(1); if (best < 0 || ms < best) best = ms } } catch (_: Exception) {}; main.post { result.success(best) } }.start()
            // the games that were added (the first time: all games Android knows of), and with "all" every app that can be opened
            "games" -> Thread {
                val l = try { games(a, call.argument<Boolean>("all") == true) } catch (_: Exception) { emptyList() }
                main.post { result.success(l) }
            }.start()
            "add" -> { GameStore.add(a, call.argument<String>("id") ?: ""); result.success(true) }
            "remove" -> { GameStore.remove(a, call.argument<String>("id") ?: ""); result.success(true) }
            "play" -> {
                val id = call.argument<String>("id") ?: ""
                val i = a.packageManager.getLaunchIntentForPackage(id)
                if (i == null || !Settings.canDrawOverlays(a)) return result.success(false)
                GameService.start(a, id)
                result.success(go(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)))
            }
            "end" -> { GameService.me?.end(); result.success(true) }
            "ask" -> { GameAccess.ask(); result.success(true) }
            "macros" -> result.success(org.json.JSONArray(GameStore.macros(a)).toString())
            "drop" -> { GameStore.drop(a, call.argument<String>("id") ?: ""); GameService.me?.draw(); result.success(true) }
            "repair" -> { GameService.repair(a.applicationContext); result.success(true) }
            "open" -> result.success(when (call.argument<String>("what")) {
                "overlay" -> go(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + a.packageName))) || go(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION))
                "store" -> go(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + GameAccess.APP))) || go(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + GameAccess.APP)))
                "about" -> go(Intent(Settings.ACTION_DEVICE_INFO_SETTINGS)) || go(Intent(Settings.ACTION_SETTINGS))
                // straight to "Wireless debugging" where the phone allows it, else the developer page with that row marked
                "dev" -> go(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS).putExtra(":settings:fragment_args_key", "toggle_adb_wireless").putExtra(":settings:show_fragment_args", android.os.Bundle().apply { putString(":settings:fragment_args_key", "toggle_adb_wireless") })) || go(Intent(Settings.ACTION_SETTINGS))
                "wifi" -> go(Intent(Settings.ACTION_WIFI_SETTINGS)) || go(Intent(Settings.ACTION_SETTINGS))
                "safety" -> go(Intent(Settings.ACTION_SECURITY_SETTINGS)) || go(Intent(Settings.ACTION_SETTINGS))
                "app" -> go(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + a.packageName)))
                "shizuku" -> a.packageManager.getLaunchIntentForPackage(GameAccess.APP)?.let { go(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } ?: false
                else -> false
            })
            else -> result.notImplemented()
        }
    }

    /** Is there a network of this kind (also when a VPN lies over it). */
    @Suppress("DEPRECATION")
    private fun nets(a: Activity, kind: Int) = try { val c = a.getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager; c.allNetworks.any { c.getNetworkCapabilities(it)?.hasTransport(kind) == true } } catch (_: Exception) { false }

    @Suppress("DEPRECATION")
    private fun games(a: Activity, all: Boolean): List<Map<String, Any?>> {
        val pm = a.packageManager
        val l = pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0).map { it.activityInfo.applicationInfo }.distinctBy { it.packageName }.filter { it.packageName != a.packageName }
        fun game(x: ApplicationInfo) = (Build.VERSION.SDK_INT >= 26 && x.category == ApplicationInfo.CATEGORY_GAME) || x.flags and ApplicationInfo.FLAG_IS_GAME != 0
        val p = GameStore.prefs(a)
        if (!p.getBoolean("found", false)) { l.filter { game(it) }.take(12).forEach { GameStore.add(a, it.packageName) }; p.edit().putBoolean("found", true).apply() }
        val mine = GameStore.games(a)
        val want = if (all) l.filter { it.packageName !in mine }.sortedWith(compareBy({ !game(it) }, { pm.getApplicationLabel(it).toString().lowercase() })) else mine.mapNotNull { id -> l.firstOrNull { it.packageName == id } }
        return want.take(200).map { mapOf("id" to it.packageName, "name" to pm.getApplicationLabel(it).toString(), "icon" to icon(pm, it), "game" to game(it)) }
    }
    private fun icon(pm: PackageManager, x: ApplicationInfo): ByteArray? = try {
        val d = pm.getApplicationIcon(x); val b = Bitmap.createBitmap(120, 120, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, 120, 120); d.draw(Canvas(b))
        ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    } catch (_: Exception) { null }
}
