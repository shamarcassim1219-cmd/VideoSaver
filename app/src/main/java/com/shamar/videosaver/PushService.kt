package com.shamar.videosaver

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/** Receives release announcements sent to the Firebase "updates" topic. */
class PushService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        super.onNewToken(token)
        // A refreshed FCM token must join the release topic too.
        AppUpdater.resubscribePush(applicationContext)
    }

    override fun onMessageReceived(m: RemoteMessage) {
        val d = m.data
        if (d["type"] != "update") return
        val code = d["code"]?.toIntOrNull() ?: return
        AppUpdater.announce(
            applicationContext,
            code,
            d["name"].orEmpty(),
            d["notes"].orEmpty(),
            d["force"] == "1"
        )
    }
}
