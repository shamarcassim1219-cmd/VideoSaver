package com.shamar.videosaver

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import kotlin.concurrent.thread

/**
 * Followed TikTok creators. Every few hours a background job reads each creator's newest videos (tikwm) and shows a
 * notification for each new one; tapping it opens the download page with the video.
 */
object Follow {
    private const val JOB_ID = 7802
    private const val CH = "follow"
    private fun sp(c: Context) = c.getSharedPreferences("follow", Context.MODE_PRIVATE)

    /** handle -> newest video id already seen ("" = not read yet) */
    private fun all(c: Context): JSONObject = try { JSONObject(sp(c).getString("list", "{}") ?: "{}") } catch (e: Exception) { JSONObject() }
    private fun save(c: Context, j: JSONObject) = sp(c).edit().putString("list", j.toString()).apply()

    fun isFollowing(c: Context, handle: String) = all(c).has(handle.lowercase())

    fun toggle(c: Context, handle: String, newestId: String): Boolean {
        val j = all(c); val h = handle.lowercase()
        val on = if (j.has(h)) { j.remove(h); false } else { j.put(h, newestId); true }
        save(c, j)
        if (on) schedule(c)
        return on
    }

    fun schedule(c: Context) {
        val js = c.getSystemService(JobScheduler::class.java) ?: return
        if (js.getPendingJob(JOB_ID) != null) return
        js.schedule(JobInfo.Builder(JOB_ID, ComponentName(c, FollowJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(2L * 60 * 60 * 1000)
            .setPersisted(true)
            .build())
    }

    fun check(c: Context) {
        val j = all(c)
        if (j.length() == 0) return
        val nm = c.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH, "New videos from creators you follow", NotificationManager.IMPORTANCE_DEFAULT))
        val keys = j.keys().asSequence().toList()
        for (h in keys) {
            val page = try { ProfileFeed.tikwm(h, "0", 6) } catch (e: Exception) { null } ?: continue
            val items = page.items.filter { !it.photo }
            if (items.isEmpty()) continue
            val seen = j.optString(h)
            j.put(h, items[0].id)
            if (seen.isEmpty()) continue
            // everything above the last seen video is new (at most 3 notifications per creator)
            val fresh = items.takeWhile { it.id != seen }.take(3)
            for (e in fresh) {
                val open = Intent(c, MainActivity::class.java).setAction(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, e.url).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                val pi = PendingIntent.getActivity(c, e.id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val n = NotificationCompat.Builder(c, CH)
                    .setSmallIcon(R.drawable.ic_stat_vidro)
                    .setContentTitle("@$h posted a new video")
                    .setContentText(e.title.ifEmpty { "Tap to download" }.take(100))
                    .setContentIntent(pi)
                    .setAutoCancel(true)
                    .build()
                try { nm.notify(e.id.hashCode(), n) } catch (x: SecurityException) { }
            }
        }
        save(c, j)
    }
}

class FollowJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        val app = applicationContext
        thread {
            try { Follow.check(app) } catch (e: Exception) { }
            jobFinished(p, false)
        }
        return true
    }

    override fun onStopJob(p: JobParameters): Boolean = true
}
