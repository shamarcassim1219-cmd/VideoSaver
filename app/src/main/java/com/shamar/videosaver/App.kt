package com.shamar.videosaver

import android.app.Application
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * When the app crashes, the reason is saved (and written to Downloads/vidro-crash-*.txt). On the next start it is
 * sent to the Vidro admin "Crash log", so the problem can be found and fixed.
 */
class App : Application() {
    override fun onCreate() {
        super.onCreate()
        val prefs = getSharedPreferences("vidro_crash", MODE_PRIVATE)
        val prev = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            try {
                val text = "Thread: ${t.name}\n" + android.util.Log.getStackTraceString(e)
                prefs.edit().putString("trace", text.take(6000)).putLong("at", System.currentTimeMillis()).commit()
                val v = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, "vidro-crash-" + System.currentTimeMillis() / 1000 + ".txt")
                    put(MediaStore.Downloads.MIME_TYPE, "text/plain")
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                }
                contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v)?.let { u ->
                    contentResolver.openOutputStream(u)?.use { it.write(text.toByteArray()) }
                }
            } catch (x: Throwable) { }
            prev?.uncaughtException(t, e)
        }
        sendPending(prefs)
    }

    /** Sends the last crash (if any) to the server; it is deleted from the phone only when the server got it. */
    private fun sendPending(prefs: android.content.SharedPreferences) {
        val trace = prefs.getString("trace", null) ?: return
        thread {
            try {
                val name = listOf(Build.MANUFACTURER, Build.MODEL).map { it.trim() }.filter { it.isNotEmpty() }.distinct().joinToString(" ").take(80)
                val ver = try { packageManager.getPackageInfo(packageName, 0).let { it.versionName + " (" + it.longVersionCode + ")" } } catch (x: Throwable) { "?" }
                val body = JSONObject().put("device", License.deviceId(applicationContext)).put("device_name", name)
                    .put("version", ver).put("android", "Android " + Build.VERSION.RELEASE).put("trace", trace)
                val c = URL(License.SERVER + "/api/crash").openConnection() as HttpURLConnection
                c.requestMethod = "POST"; c.connectTimeout = 10_000; c.readTimeout = 10_000; c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(body.toString().toByteArray()) }
                if (c.responseCode in 200..299) prefs.edit().remove("trace").apply()
            } catch (x: Throwable) { }
        }
    }
}
