package com.shamar.videosaver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Handles the "Cancel" button on the update-download notification. */
class UpdateActionReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == AppUpdater.ACTION_CANCEL) {
            try { AppUpdater.cancel(c.applicationContext) } catch (_: Throwable) {}
        }
    }
}
