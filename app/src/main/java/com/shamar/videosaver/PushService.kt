package com.shamar.videosaver

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/** Receives the push the moment a new version is released and shows the "new update" notification. */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(m: RemoteMessage) {
        val d = m.data
        if (d["type"] != "update") return
        AppUpdater.announce(
            applicationContext,
            d["code"]?.toIntOrNull() ?: return,
            d["name"].orEmpty(),
            d["notes"].orEmpty(),
            d["force"] == "1"
        )
    }
}
