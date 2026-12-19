package com.shamar.videosaver

import android.app.job.JobParameters
import android.app.job.JobService
import kotlin.concurrent.thread

/** Wakes up now and then in the background and asks the server whether a newer version of the app exists. */
class UpdateCheckJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        val app = applicationContext
        thread {
            try { AppUpdater.backgroundCheck(app) } catch (e: Exception) { }
            jobFinished(p, false)
        }
        return true
    }

    override fun onStopJob(p: JobParameters): Boolean = true
}
