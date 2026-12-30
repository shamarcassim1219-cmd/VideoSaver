package com.shamar.videosaver

import android.app.DownloadManager
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * App updates in the background (same file in Zanebot and Shamar). Android's own DownloadManager gets the APK, so the
 * download goes on when the app is closed, waits when the network drops, and shows its progress in the notification bar.
 * When it is finished and signed with our own key, a notification says "tap to install".
 *   - found by itself (app opened, push message, or the 6-hourly check): only on Wi-Fi
 *   - the person tapped "Update now": on mobile data too
 */
object UpdateDownloader {
    private const val NOTIF_ID = 880011
    private const val JOB_ID = 880012

    private fun prefs(c: Context) = c.getSharedPreferences("update_dl", Context.MODE_PRIVATE)
    private fun dm(c: Context) = c.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
    private fun fileFor(c: Context, code: Int): File? = c.getExternalFilesDir(null)?.let { File(it, "update-$code.apk") }
    fun currentId(c: Context) = prefs(c).getLong("id", -1L)

    fun versionCode(c: Context): Int = try {
        val pi = c.packageManager.getPackageInfo(c.packageName, 0)
        if (Build.VERSION.SDK_INT >= 28) pi.longVersionCode.toInt() else @Suppress("DEPRECATION") pi.versionCode
    } catch (e: Exception) { 0 }

    fun versionName(c: Context): String = try {
        c.packageManager.getPackageInfo(c.packageName, 0).versionName.orEmpty()
    } catch (e: Exception) { "" }

    /** Starts the download, or keeps the one that is already running / finished. false = this phone cannot do it. */
    @Synchronized
    fun start(c: Context, url: String, code: Int, name: String, metered: Boolean, url2: String = ""): Boolean {
        if (!url.startsWith("https://") || code <= versionCode(c)) return false
        val p = prefs(c)
        if (p.getInt("code", 0) == code) {
            val now = status(c)
            val state = now["state"]
            if (state == "ready") return true
            // nothing came for two minutes: Android's downloader is stuck, start it again
            val stuck = (now["got"] as? Long ?: 0L) <= 0L && now["wait"] != "wifi" && System.currentTimeMillis() - p.getLong("at", 0L) > 120_000L
            // a Wi-Fi only download becomes a normal one when the person asks for it
            if (state == "running" && !stuck && (!metered || p.getBoolean("metered", false))) return true
        }
        val noSmall = p.getInt("noSmall", 0) == code
        clear(c)
        // first only what changed; when there is no such file for the APK of this phone, the whole one
        val small = if (noSmall) "" else smallUrl(c, code, name)
        return try {
            val req = DownloadManager.Request(Uri.parse(small.ifEmpty { url }))
                .setTitle("Zonara $name")
                .setDescription("Update")
                .setMimeType("application/vnd.android.package-archive")
                .setDestinationInExternalFilesDir(c, null, if (small.isEmpty()) "update-$code.apk" else "update-$code.patch")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                .setAllowedOverMetered(metered)
                .setAllowedOverRoaming(metered)
            val id = dm(c).enqueue(req)
            p.edit().putLong("id", id).putInt("code", code).putString("name", name).putString("url", url).putString("url2", url2).putBoolean("metered", metered).putBoolean("small", small.isNotEmpty()).putLong("at", System.currentTimeMillis()).apply()
            true
        } catch (e: Exception) { false }
    }

    /** Forgets the download and deletes its file. */
    @Synchronized
    fun clear(c: Context) {
        val p = prefs(c)
        val id = p.getLong("id", -1L)
        if (id >= 0) try { dm(c).remove(id) } catch (e: Exception) { }
        c.getExternalFilesDir(null)?.listFiles()?.filter { it.name.startsWith("update-") && (it.name.endsWith(".apk") || it.name.endsWith(".patch") || it.name.endsWith(".part")) }?.forEach { it.delete() }
        p.edit().remove("small").remove("id").remove("code").remove("name").remove("url").remove("metered").remove("ready").apply()
    }

    private const val FILES = "https://github.com/shamarcassim1219-cmd/VideoSaver/releases/download"

    /** Where the small update for exactly the APK of this phone would be, "" = it cannot be known. */
    fun smallUrl(c: Context, code: Int, name: String): String {
        if (!Regex("[0-9.]+").matches(name)) return ""
        val id = myId(c)
        return if (id.isEmpty()) "" else "$FILES/msbot-v$name-$code/$id.patch"
    }

    /** The first 16 of the SHA-256 of the installed APK; read once for each installed version. */
    private fun myId(c: Context): String = try {
        val p = prefs(c)
        val f = File(c.applicationInfo.sourceDir)
        val k = "${f.path} ${f.length()} ${f.lastModified()}"
        if (p.getString("mineOf", "") == k) p.getString("mine", "").orEmpty()
        else Delta.hex(Delta.sha(f)).take(16).also { p.edit().putString("mineOf", k).putString("mine", it).apply() }
    } catch (e: Exception) { "" }

    @Volatile private var joining = 0

    /** The small update is here: the new APK is made from the installed one, beside the screen. */
    private fun join(c: Context, code: Int, file: File) {
        joining = code
        Thread {
            val patch = File(file.parentFile, "update-$code.patch")
            val made = try { Delta.apply(File(c.applicationInfo.sourceDir), patch, file); verify(c, file.absolutePath) } catch (e: Throwable) {
                android.util.Log.w("ZonaraUpdate", "small update: ${e.message}"); false
            }
            synchronized(this) {
                val p = prefs(c)
                if (p.getInt("code", 0) == code && p.getBoolean("small", false)) {
                    if (made) { patch.delete(); p.edit().putBoolean("ready", true).apply() } else whole(c)
                } else file.delete()   // stopped meanwhile
                joining = 0
            }
            if (made) finished(c)
        }.start()
    }

    /** No small update, or it did not fit: the whole APK, without asking again. */
    private fun whole(c: Context): Boolean {
        val p = prefs(c)
        val code = p.getInt("code", 0)
        val url = p.getString("url", "").orEmpty()
        val url2 = p.getString("url2", "").orEmpty()
        val name = p.getString("name", "").orEmpty()
        val metered = p.getBoolean("metered", false)
        p.edit().putInt("noSmall", code).apply()
        clear(c)
        return start(c, url, code, name, metered, url2)
    }

    /** state: none | running | ready | failed; wait: "wifi" / "net" while it is waiting; got / total in bytes; path when ready. */
    @Synchronized
    fun status(c: Context): Map<String, Any> {
        val p = prefs(c)
        val id = p.getLong("id", -1L)
        val code = p.getInt("code", 0)
        if (id < 0) return mapOf("state" to "none")
        if (code <= versionCode(c)) { clear(c); return mapOf("state" to "none") }   // already installed
        val file = fileFor(c, code) ?: return mapOf("state" to "none")
        if (p.getBoolean("ready", false)) {
            if (file.length() > 0) return mapOf("state" to "ready", "code" to code, "path" to file.absolutePath)
            clear(c)
            return mapOf("state" to "none")
        }
        dm(c).query(DownloadManager.Query().setFilterById(id))?.use { q ->
            if (!q.moveToFirst()) return@use
            fun n(col: String) = q.getLong(q.getColumnIndexOrThrow(col))
            val got = n(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
            val total = n(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
            if (p.getBoolean("small", false)) when (n(DownloadManager.COLUMN_STATUS).toInt()) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    if (joining != code) join(c.applicationContext, code, file)
                    return mapOf("state" to "running", "code" to code, "got" to total, "total" to total, "small" to true, "join" to true)
                }
                DownloadManager.STATUS_FAILED -> return if (whole(c)) mapOf("state" to "running", "code" to code, "got" to 0L, "total" to 0L) else mapOf("state" to "failed", "code" to code)
            }
            return when (n(DownloadManager.COLUMN_STATUS).toInt()) {
                DownloadManager.STATUS_SUCCESSFUL ->
                    if (verify(c, file.absolutePath)) {
                        p.edit().putBoolean("ready", true).apply()
                        mapOf("state" to "ready", "code" to code, "path" to file.absolutePath)
                    } else { clear(c); mapOf("state" to "failed", "code" to code, "bad" to true) }
                DownloadManager.STATUS_FAILED -> mapOf("state" to "failed", "code" to code)
                DownloadManager.STATUS_PAUSED -> mapOf("state" to "running", "code" to code, "got" to got, "total" to total, "small" to p.getBoolean("small", false),
                    "wait" to (if (n(DownloadManager.COLUMN_REASON).toInt() == DownloadManager.PAUSED_QUEUED_FOR_WIFI) "wifi" else "net"))
                else -> mapOf("state" to "running", "code" to code, "got" to got, "total" to total, "small" to p.getBoolean("small", false))
            }
        }
        clear(c)   // cancelled by the person in the notification bar
        return mapOf("state" to "none")
    }

    /** The download ended (called from UpdateReceiver, off the main thread). */
    fun finished(c: Context) {
        val p = prefs(c)
        val code = p.getInt("code", 0)
        val name = p.getString("name", "").orEmpty()
        val url = p.getString("url", "").orEmpty()
        val url2 = p.getString("url2", "").orEmpty()
        val metered = p.getBoolean("metered", false)
        when (status(c)["state"]) {
            "ready" -> {
                p.edit().remove("tries").apply()
                val open = c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return
                open.putExtra("route", "update").addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                PushService.show(c, "Zonara $name", "The update is downloaded. Tap to install it.", open, "updates", "App updates", NOTIF_ID)
            }
            "failed" -> {
                // a broken connection: twice again by itself, after that the app offers "Update now"
                val tries = if (p.getInt("triesCode", 0) == code) p.getInt("tries", 0) else 0
                if (tries < 2) {
                    p.edit().putInt("tries", tries + 1).putInt("triesCode", code).apply()
                    // the second time from the other place
                    if (tries == 1 && url2.startsWith("https://")) start(c, url2, code, name, metered) else start(c, url, code, name, metered, url2)
                }
            }
        }
    }

    /** The file for this phone's processor, from Cloudflare's data centre near it (see lib/core/updater.dart). "" = not a normal version name. */
    private fun near(name: String, code: Int): String {
        if (code <= 0 || !Regex("[0-9.]+").matches(name)) return ""
        val part = when (Build.SUPPORTED_ABIS.firstOrNull()) { "arm64-v8a" -> "-arm64"; "armeabi-v7a" -> "-arm32"; else -> "" }
        return "https://zanebot.online/get/Zanebot-$name-$code$part.apk"
    }

    fun cancelNotification(c: Context) = (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTIF_ID)

    /** Asks the server for the newest version and gets it on Wi-Fi. Runs on a background thread. */
    fun checkServer(c: Context) {
        val api = prefs(c).getString("api", "").orEmpty()
        if (!api.startsWith("https://")) return
        try {
            val con = URL(api).openConnection() as HttpURLConnection
            con.connectTimeout = 10_000
            con.readTimeout = 10_000
            val j = try { org.json.JSONObject(con.inputStream.bufferedReader().readText()) } finally { con.disconnect() }
            val name = j.optString("name"); val code = j.optInt("code")
            // a small update (same version) waits in Settings: nothing by itself, no notification
            if (name == versionName(c) && !j.optBoolean("force") && j.optInt("min") <= versionCode(c)) return
            start(c, near(name, code).ifEmpty { j.optString("url") }, code, name, false, j.optString("url"))
        } catch (e: Exception) { }
    }

    /** Remembers the update address and looks for a new version every 6 hours on Wi-Fi, also while the app is closed. */
    fun schedule(c: Context, api: String) {
        prefs(c).edit().putString("api", api).apply()
        val js = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        if (js.allPendingJobs.any { it.id == JOB_ID }) return
        try {
            js.schedule(JobInfo.Builder(JOB_ID, ComponentName(c, UpdateJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
                .setPeriodic(6 * 3600_000L)
                .build())
        } catch (e: Exception) { }
    }

    /** SHA-256 of the first signing certificate, or "". */
    @Suppress("DEPRECATION")
    private fun sigHash(info: PackageInfo?): String {
        if (info == null) return ""
        val sigs = if (Build.VERSION.SDK_INT >= 28) {
            // Android 9 does not fill in signingInfo for an APK file, only the older list
            val s = info.signingInfo
            (if (s == null) info.signatures else if (s.hasMultipleSigners()) s.apkContentsSigners else s.signingCertificateHistory)?.toList() ?: emptyList()
        } else info.signatures?.toList() ?: emptyList()
        val first = sigs.firstOrNull() ?: return ""
        return MessageDigest.getInstance("SHA-256").digest(first.toByteArray()).joinToString("") { "%02X".format(it) }
    }

    /** Security: the APK must be THIS app, signed with the same key as the running one. */
    @Suppress("DEPRECATION")
    fun verify(c: Context, path: String): Boolean = try {
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES else PackageManager.GET_SIGNATURES
        val apk = c.packageManager.getPackageArchiveInfo(path, flags)
        val mine = sigHash(c.packageManager.getPackageInfo(c.packageName, flags))
        File(path).length() > 0 && apk != null && apk.packageName == c.packageName && mine.isNotEmpty() && sigHash(apk) == mine
    } catch (e: Exception) { false }
}

/** Android says a download ended. Exported because the system's download app sends it; it only looks at our own download. */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = i.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L)
        if (id < 0 || id != UpdateDownloader.currentId(c)) return
        val done = goAsync()
        Thread { try { UpdateDownloader.finished(c.applicationContext) } finally { done.finish() } }.start()
    }
}

class UpdateJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        Thread { try { UpdateDownloader.checkServer(applicationContext) } finally { jobFinished(p, false) } }.start()
        return true
    }
    override fun onStopJob(p: JobParameters) = true
}
