package com.shamar.videosaver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Environment
import android.os.IBinder
import android.provider.MediaStore
import java.util.concurrent.LinkedBlockingQueue
import kotlin.concurrent.thread

/**
 * Downloads a copied social media link in the best quality without opening the app. Shows its progress as a
 * notification; the file goes to Downloads/VideoSaver/<site> like every other download.
 */
class QuickDownloadService : Service() {
    companion object {
        private const val CH = "quick_min"
        private const val DONE_CH = "quick_done_min"
        private const val NID = 42
        private val recent = HashMap<String, Long>()

        fun isSocial(u: String): Boolean {
            val h = try { android.net.Uri.parse(u).host?.lowercase() ?: "" } catch (e: Exception) { "" }
            return listOf("tiktok", "facebook", "fb.watch", "fb.com", "instagram", "youtube", "youtu.be", "twitter", "x.com", "threads").any { h.contains(it) }
        }

        fun start(c: Context, url: String, force: Boolean = false, selector: String = "", label: String = "", audio: Boolean = false, retry: Boolean = false) {
            synchronized(recent) {
                val now = System.currentTimeMillis()
                val gap = now - (recent[url] ?: 0L)
                // the exact same link is never downloaded again within 90 s (covers a delayed duplicate
                // "copy link" accessibility event, the share-sheet echo, or the person tapping twice by mistake)
                // a tap on the floating button (force) only ignores a double tap within 5 s, so tapping again after a failed try works
                if (gap < (if (force) 5_000 else 90_000) && !retry) return   // a Retry the person tapped is never ignored
                recent.entries.removeAll { now - it.value > 90_000 }
                recent[url] = now
            }
            Pending.markHandled(c, url)
            c.startForegroundService(Intent(c, QuickDownloadService::class.java).putExtra("url", url)
                .putExtra("sel", selector).putExtra("label", label).putExtra("audio", audio))
        }
    }

    private class Job(val u: String, val sel: String, val label: String, val audio: Boolean)
    private val queue = LinkedBlockingQueue<Job>()
    private var worker: Thread? = null
    private lateinit var nm: NotificationManager

    override fun onBind(i: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        nm = getSystemService(NotificationManager::class.java)
        for (old in listOf("quick", "quick_done_silent")) { try { nm.deleteNotificationChannel(old) } catch (e: Exception) { } }
        nm.createNotificationChannel(NotificationChannel(CH, "Quick downloads", NotificationManager.IMPORTANCE_MIN))
        // the old "finished" channel (sound + pop-up from the top) is removed; the new one is silent, it only shows in the notification bar
        try { nm.deleteNotificationChannel(CH + "_done") } catch (e: Exception) { }
        nm.createNotificationChannel(NotificationChannel(DONE_CH, "Quick download finished", NotificationManager.IMPORTANCE_MIN))
        val n = note("Getting the video...", "", -1)
        if (Build.VERSION.SDK_INT >= 29) startForeground(NID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(NID, n)
    }

    private fun note(title: String, text: String, pct: Int): Notification {
        val open = PendingIntent.getActivity(this, 71, Intent(this, DownloadsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, CH)
            .setSmallIcon(R.drawable.ic_stat_vidro)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setProgress(100, pct.coerceAtLeast(0), pct < 0)
            .build()
    }

    private val lock = Any()
    private var lastStart = 0
    private var workers = 0
    private val maxWorkers = 3

    override fun onStartCommand(i: Intent?, flags: Int, id: Int): Int {
        // every start request must reach startForeground (even when the service was already running),
        // otherwise Android stops the whole app ("did not then call startForeground")
        try {
            val n = note("Getting the video...", "", -1)
            if (Build.VERSION.SDK_INT >= 29) startForeground(NID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(NID, n)
        } catch (e: Exception) { }
        synchronized(lock) {
            lastStart = id
            i?.getStringExtra("url")?.let {
                queue.add(Job(it, i.getStringExtra("sel").orEmpty(), i.getStringExtra("label").orEmpty(), i.getBooleanExtra("audio", false)))
            }
            // up to 3 links are worked on at the same time, so one slow link never keeps the others waiting
            if (workers < maxWorkers) {
                workers++
                thread { workerLoop() }
            }
        }
        return START_NOT_STICKY
    }

    private fun workerLoop() {
        while (true) {
            val j = synchronized(lock) {
                val next = queue.poll()
                if (next == null) workers--   // decided under the same lock a new job is added with: no job is lost
                next
            } ?: break
            try { runOne(j) } catch (e: Throwable) { }
        }
        // the last worker out closes the service (and only when no newer start request came in)
        val last = synchronized(lock) { if (workers == 0) lastStart else -1 }
        if (last >= 0) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf(last)
        }
    }

    private fun say(t: String) {
        android.os.Handler(android.os.Looper.getMainLooper()).post { android.widget.Toast.makeText(applicationContext, t, android.widget.Toast.LENGTH_LONG).show() }
    }

    private fun done(title: String, text: String, tap: Intent, popup: Boolean = false) {
        if (popup) say(title + if (text.isNotEmpty()) ". " + text.take(60) else "")
        val pi = PendingIntent.getActivity(this, System.nanoTime().toInt(), tap.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = Notification.Builder(this, DONE_CH).setSmallIcon(R.drawable.ic_stat_vidro)
            .setContentTitle(title).setContentText(text).setContentIntent(pi).setAutoCancel(true).build()
        try { nm.notify(System.currentTimeMillis().toInt(), n) } catch (e: SecurityException) { }
    }

    private fun online(): Boolean = try {
        val cm = getSystemService(android.net.ConnectivityManager::class.java)
        cm.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    } catch (e: Exception) { true }

    /** No internet: waits (as long as it takes) instead of failing. */
    private fun waitOnline(name: String) {
        if (online()) return
        nm.notify(NID, note("Waiting for internet...", name, -1))
        while (!online()) Thread.sleep(2000)
    }

    /** A photo post (no video): its pictures are saved. Returns false when the page had none. */
    private fun savePhotos(u: String): Boolean {
        nm.notify(NID, note("Getting the photos...", u, -1))
        val list = try { PhotoGrab.find(u) } catch (e: Exception) { emptyList() }
        if (list.isEmpty()) return false
        val folder = siteFolder(u)
        val stamp = System.currentTimeMillis().toString().takeLast(6)
        var n = 0
        list.forEachIndexed { i, img ->
            nm.notify(NID, note("Saving photos \u2022 ${i + 1}/${list.size}", folder, (i * 100) / list.size))
            val b = PhotoGrab.bytes(img) ?: return@forEachIndexed
            val low = img.substringBefore('?').lowercase()
            val (ext, mime) = when {
                low.endsWith(".png") -> "png" to "image/png"
                low.endsWith(".webp") -> "webp" to "image/webp"
                else -> "jpg" to "image/jpeg"
            }
            try {
                val v = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, "${folder}_photo_${stamp}_${i + 1}.$ext")
                    put(MediaStore.Downloads.MIME_TYPE, mime)
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver/" + folder)
                }
                val dst = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: return@forEachIndexed
                try { contentResolver.openOutputStream(dst)!!.use { it.write(b) } }
                catch (e: Exception) { try { contentResolver.delete(dst, null, null) } catch (x: Exception) { }; return@forEachIndexed }
                n++
            } catch (e: Exception) { }
        }
        if (n == 0) return false
        done("Saved \u2022 $n photo" + (if (n > 1) "s" else ""), folder, Intent(this, DownloadsActivity::class.java))
        return true
    }

    /** TikTok without yt-dlp: the play address written in the video page, downloaded in parts. True when saved. */
    private fun runTikTokQuick(job: Job): Boolean {
        val u = job.u
        val stream = try { TikTokStream.quick(u) } catch (e: Throwable) { null } ?: return false
        val dl = Dl("TikTok video").apply { sub = "TikTok"; folder = siteFolder(u); text = "Starting..."; percent = -1 }
        Store.downloads.add(dl)
        val tmp = java.io.File(cacheDir, "vsq_" + Integer.toHexString(u.hashCode()) + ".mp4")
        var last = 0L
        try {
            FastGet.download(stream.url, stream.headers, tmp, { dl.cancelled }, { while (dl.paused && !dl.cancelled) Thread.sleep(200) }) { pct, sp ->
                dl.percent = pct; dl.speed = sp
                dl.base = "$pct%"; dl.text = if (sp.isNotEmpty()) "$pct% • $sp" else "$pct%"
                val now = System.currentTimeMillis()
                if (now - last > 700) { last = now; nm.notify(NID, note("Downloading • $pct%", "TikTok" + if (sp.isNotEmpty()) "  •  $sp" else "", pct)) }
            }
            if (tmp.length() < 10_000L) throw Exception("empty")
            dl.percent = 99; dl.text = "Saving"
            val name = "TikTok_" + System.currentTimeMillis().toString().takeLast(8)
            val v = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, "$name.mp4")
                put(MediaStore.Downloads.MIME_TYPE, "video/mp4")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver/" + siteFolder(u))
            }
            val dst = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: throw Exception("save")
            try {
                tmp.inputStream().use { i -> contentResolver.openOutputStream(dst)!!.use { o -> i.copyTo(o, 1048576) } }
            } catch (e: Throwable) { try { contentResolver.delete(dst, null, null) } catch (x: Exception) { }; throw e }
            try { tmp.delete() } catch (e: Exception) { }
            dl.uri = dst.toString(); dl.mime = "video/mp4"
            dl.percent = 100; dl.speed = ""
            dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
            dl.state = 1
            done("Saved \u2022 TikTok", name, Intent(this, DownloadsActivity::class.java))
            return true
        } catch (e: DlCancelled) {
            try { tmp.delete() } catch (x: Exception) { }
            Store.downloads.remove(dl)
            return true   // the person cancelled: nothing more to try
        } catch (e: Throwable) {
            try { tmp.delete() } catch (x: Exception) { }
            Store.downloads.remove(dl)
            return false  // the normal error message / photo check follows
        }
    }

    private fun runOne(job: Job) {
        val u = job.u
        val sel0 = job.sel
        val openPage = Intent(this, MainActivity::class.java).setAction(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, u)
        val st = License.status(this)
        if (st == License.Status.NONE || st == License.Status.EXPIRED) {
            done("Vidro key needed", "Open Vidro to activate your key", Intent(this, MainActivity::class.java), popup = true); return
        }
        if (AppUpdater.mustUpdateNow(this)) {
            done("Update Vidro to keep downloading", "A required update is ready. Open Vidro to update.", Intent(this, MainActivity::class.java), popup = true); return
        }
        Pending.add(this, u, sel0, job.label, job.audio)
        nm.notify(NID, note("Getting the video...", u, -1))
        // the Downloads screen shows it right away, like a download started in the app
        val wait = Dl(siteFolder(u) + " video").apply { text = "Getting the video..."; folder = siteFolder(u) }
        Store.downloads.add(wait)
        // a Facebook photo link: pictures straight away (yt-dlp only reads videos)
        val low = u.lowercase()
        if ((low.contains("facebook.com") || low.contains("fb.com")) && (low.contains("/photo") || low.contains("photo.php") || low.contains("/photos/"))) {
            waitOnline("Getting the photos")
            if (savePhotos(u)) { Store.downloads.remove(wait); Pending.remove(this, u, sel0); return }
        }
        var yi: YtDlp.Info? = null
        val tiktok = low.contains("tiktok.com")
        val tries = if (tiktok) 2 else 3
        for (k in 1..tries) {
            if (wait.cancelled) break
            waitOnline("Getting the video")
            wait.text = "Getting the video... (try $k/$tries)"
            // 40 s at most for one try (it used to be 90 s x 4, which looked like a download that never starts)
            yi = try { YtDlp.info(applicationContext, u, android.net.Uri.parse(u).host ?: "", timeoutSec = 40) } catch (e: Exception) { null }
            if (yi != null) break
            if (k < tries) Thread.sleep(1500L * k)
        }
        Store.downloads.remove(wait)
        // TikTok: yt-dlp could not read it (or was too slow): the video page itself is read and the file is
        // fetched in many parts at once
        if (yi == null && tiktok && !wait.cancelled && runTikTokQuick(job)) {
            Pending.remove(this, u, sel0)
            return
        }
        val f = yi?.fmts?.firstOrNull()
        if ((yi == null || (f == null && sel0.isEmpty())) && !wait.cancelled && savePhotos(u)) {
            Pending.remove(this, u, sel0)
            return
        }
        if (yi == null || (f == null && sel0.isEmpty())) {
            Pending.remove(this, u, sel0)
            if (wait.cancelled) return
            val why = YtDlp.lastError.take(80)
            done("Could not read this video", if (!online()) Err.NO_NET else if (why.isNotEmpty()) why else Err.SERVER, openPage, popup = true)
            // the background way did not work: the app's own screen takes over (needs the pop-up permission the bubble already uses)
            try { startActivity(Intent(openPage).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (e: Exception) { }
            return
        }
        val sel = sel0.ifEmpty { f!!.selector }
        val label = job.label.ifEmpty { f?.label ?: "Best" }
        val name = safeFileName(yi.title)
        // same name as the in-app download, so a download stopped by an update goes on from its saved part
        val base = if (sel0.isNotEmpty()) "vsdl_" + Integer.toHexString((u + "|" + sel0).hashCode()) else "vsq_" + Integer.toHexString(u.hashCode())
        val dl = Dl(safeFileName(yi.title, 80, "video")).apply {
            thumb = yi.thumb
            sub = yi.site + " " + label
            folder = if (job.audio) "Audio" else siteFolder(u)
            text = "Starting..."
            percent = -1
        }
        Store.downloads.add(dl)
        try {
            var last = 0L
            var got: java.io.File? = null
            var tries = 0
            while (got == null) {
                waitOnline(name)
                try {
                    // a dropped connection: yt-dlp goes on from the part already saved
                    got = YtDlp.download(applicationContext, u, sel, job.audio, base, { dl.cancelled },
                        { while (dl.paused && !dl.cancelled) Thread.sleep(200) }, { pct, sp ->
                        dl.percent = pct; dl.speed = sp
                        dl.base = "$pct%"; dl.text = if (sp.isNotEmpty()) "$pct% • $sp" else "$pct%"
                        val now = System.currentTimeMillis()
                        if (now - last > 700) { last = now; nm.notify(NID, note("Downloading • $pct%", name + if (sp.isNotEmpty()) "  •  $sp" else "", pct)) }
                    }, audioFmt = if (label == "MP3") "mp3" else "m4a")
                } catch (e: Exception) {
                    if (dl.cancelled) throw DlCancelled()
                    if (!online()) { dl.text = "Waiting for internet..."; dl.percent = -1 }
                    if (online() && ++tries >= 4) throw e
                    Thread.sleep(3000)
                }
            }
            val file = got
            dl.percent = 99; dl.text = "Saving"
            val ext = file.extension.lowercase().ifEmpty { if (job.audio) "m4a" else "mp4" }
            val v = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, "$name.$ext")
                put(MediaStore.Downloads.MIME_TYPE, if (job.audio) (if (ext == "mp3") "audio/mpeg" else "audio/mp4") else if (ext == "webm") "video/webm" else "video/mp4")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver/" + if (job.audio) "Audio" else siteFolder(u))
            }
            val dst = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: throw Exception("save")
            try {
                file.inputStream().use { i -> contentResolver.openOutputStream(dst)!!.use { o -> i.copyTo(o, 1048576) } }
            } catch (e: Throwable) { try { contentResolver.delete(dst, null, null) } catch (x: Exception) { }; throw e }
            try { YtDlp.cleanup(applicationContext, base) } catch (e: Exception) { }
            Pending.remove(this, u, sel0)
            dl.uri = dst.toString(); dl.mime = v.getAsString(MediaStore.Downloads.MIME_TYPE)
            dl.percent = 100; dl.speed = ""
            dl.text = "Completed. Saved in Downloads/VideoSaver/${dl.folder}"
            dl.state = 1
            done("Saved • " + label, name, Intent(this, DownloadsActivity::class.java))
        } catch (e: DlCancelled) {
            try { YtDlp.cleanup(applicationContext, base) } catch (x: Exception) { }
            Pending.remove(this, u, sel0)
            Store.downloads.remove(dl)
        } catch (e: Throwable) {
            try { YtDlp.cleanup(applicationContext, base) } catch (x: Exception) { }
            Pending.remove(this, u, sel0)
            if (dl.cancelled) { Store.downloads.remove(dl); return }
            val m = Err.text(applicationContext, e)
            dl.text = "Failed. $m"
            dl.speed = ""
            dl.state = 2
            dl.retry = { start(applicationContext, u, force = true, selector = sel0, label = job.label, audio = job.audio, retry = true) }
            done("Download failed", m, openPage, popup = true)
            try { startActivity(Intent(openPage).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (e: Exception) { }
        }
    }
}
