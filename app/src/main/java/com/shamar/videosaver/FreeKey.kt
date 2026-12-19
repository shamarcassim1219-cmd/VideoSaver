package com.shamar.videosaver

import android.app.Activity
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.unity3d.ads.IUnityAdsInitializationListener
import com.unity3d.ads.IUnityAdsLoadListener
import com.unity3d.ads.IUnityAdsShowListener
import com.unity3d.ads.UnityAds
import com.unity3d.ads.UnityAdsShowOptions
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Free key: the person watches N rewarded ads (Unity Ads), then the server gives one key that
 * works for a limited time (1 hour). When it has ended the phone can watch the ads again. The Game ID, placement and the
 * number of ads come from the server (admin panel -> Free keys), so no rebuild is needed.
 */
object FreeKey {
    class Info(
        val enabled: Boolean, val ads: Int, val gameId: String, val placement: String,
        val test: Boolean, val claimed: Boolean, val capped: Boolean, val key: String,
        val minutes: Int = 60, val expires: Long = 0L, val now: Long = 0L,
    )

    /** Background thread only. Returns null when the server cannot be reached. */
    private fun post(c: Context, path: String, extra: JSONObject = JSONObject()): JSONObject? = try {
        val conn = URL(License.SERVER + path).openConnection() as HttpURLConnection
        conn.requestMethod = "POST"
        conn.connectTimeout = 12_000
        conn.readTimeout = 12_000
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/json")
        val name = listOf(Build.MANUFACTURER, Build.MODEL).map { it.trim() }.filter { it.isNotEmpty() }
            .distinct().joinToString(" ").take(80)
        extra.put("device", License.deviceId(c)).put("device_name", name)
        conn.outputStream.use { it.write(extra.toString().toByteArray()) }
        val http = conn.responseCode
        val text = (if (http in 200..299) conn.inputStream else conn.errorStream)
            ?.bufferedReader()?.use { it.readText() } ?: ""
        JSONObject(text)
    } catch (e: Exception) { null }

    fun status(c: Context): Info? {
        val r = post(c, "/api/free/status") ?: return null
        if (!r.optBoolean("ok")) return null
        return Info(
            enabled = r.optBoolean("enabled"), ads = r.optInt("ads", 5).coerceIn(1, 10),
            gameId = r.optString("game_id"), placement = r.optString("placement", "Rewarded_Android"),
            test = r.optBoolean("test", true), claimed = r.optBoolean("claimed"),
            capped = r.optBoolean("capped"), key = r.optString("key"),
            minutes = r.optInt("minutes", 60).coerceIn(1, 1440), expires = r.optLong("expires", 0L), now = r.optLong("now", 0L),
        )
    }

    /** Tells the server the ads are starting (it measures the time). Returns the server answer. */
    fun start(c: Context): JSONObject? = post(c, "/api/free/start")

    /** Call after all ads were watched. Answer has ok + key. */
    fun claim(c: Context, ads: Int): JSONObject? = post(c, "/api/free/claim", JSONObject().put("ads", ads))
}

/** Shows `info.ads` rewarded ads one after another. Call begin() on the main thread. */
class FreeAds(
    private val activity: Activity,
    private val info: FreeKey.Info,
    private val progress: (shown: Int, total: Int) -> Unit,
    private val finished: (ok: Boolean, message: String) -> Unit,
) {
    private val ui = Handler(Looper.getMainLooper())

    private companion object {
        @Volatile var initedFor: String? = null   // Game ID + test flag the SDK was started with
        const val MAX_RETRIES = 6                 // per ad; "no fill" usually clears within seconds
    }
    private var shown = 0
    private var retries = 0
    private var over = false
    private var lastError = ""

    private fun alive() = !over && !activity.isFinishing && !activity.isDestroyed

    private fun end(ok: Boolean, msg: String) {
        if (over) return
        over = true
        finished(ok, msg)
    }

    fun begin() {
        progress(0, info.ads)
        if (info.gameId.isBlank()) { end(false, "Ads are not set up yet (no Game ID)."); return }
        val tag = info.gameId + "|" + info.test
        if (initedFor == tag && UnityAds.isInitialized) { next(); return }
        UnityAds.initialize(activity.applicationContext, info.gameId, info.test, object : IUnityAdsInitializationListener {
            override fun onInitializationComplete() { initedFor = tag; ui.post { if (alive()) next() } }
            override fun onInitializationFailed(error: UnityAds.UnityAdsInitializationError?, message: String?) {
                initedFor = null
                ui.post { end(false, "Ads could not start (${error ?: "unknown"}). Check your internet / Private DNS and try again.") }
            }
        })
    }

    private fun next() {
        if (!alive()) return
        if (shown >= info.ads) { end(true, ""); return }
        UnityAds.load(info.placement, object : IUnityAdsLoadListener {
            override fun onUnityAdsAdLoaded(placementId: String?) { ui.post { show() } }
            override fun onUnityAdsFailedToLoad(placementId: String?, error: UnityAds.UnityAdsLoadError?, message: String?) {
                lastError = "${error ?: "unknown"}: ${message ?: ""}".trim()
                android.util.Log.w("FreeAds", "load failed for '$placementId' -> $lastError")
                // A wrong placement / Game ID will never fix itself, so don't keep retrying.
                val fatal = error == UnityAds.UnityAdsLoadError.INVALID_ARGUMENT ||
                    error == UnityAds.UnityAdsLoadError.INITIALIZE_FAILED
                ui.post { if (fatal) end(false, "Ad setup problem ($lastError). Check the Game ID and placement in the admin panel.") else retryOrFail() }
            }
        })
    }

    private fun retryOrFail() {
        if (!alive()) return
        retries++
        if (retries > MAX_RETRIES) {
            end(false, "No ad is available right now. Please try again in a few minutes." +
                if (lastError.isNotEmpty()) " [$lastError]" else "")
            return
        }
        // wait a little longer each time: 2s, 4s, 6s ...
        ui.postDelayed({ next() }, 2000L * retries)
    }

    private fun show() {
        if (!alive()) return
        UnityAds.show(activity, info.placement, UnityAdsShowOptions(), object : IUnityAdsShowListener {
            override fun onUnityAdsShowFailure(placementId: String?, error: UnityAds.UnityAdsShowError?, message: String?) {
                lastError = "${error ?: "unknown"}: ${message ?: ""}".trim()
                android.util.Log.w("FreeAds", "show failed for '$placementId' -> $lastError")
                ui.post { retryOrFail() }
            }
            override fun onUnityAdsShowStart(placementId: String?) {}
            override fun onUnityAdsShowClick(placementId: String?) {}
            override fun onUnityAdsShowComplete(placementId: String?, state: UnityAds.UnityAdsShowCompletionState?) {
                ui.post {
                    if (state == UnityAds.UnityAdsShowCompletionState.COMPLETED) {
                        shown++
                        retries = 0
                        lastError = ""
                        if (alive()) { progress(shown, info.ads); next() }
                    } else {
                        end(false, "Please watch the whole ad to get the free key.")
                    }
                }
            }
        })
    }
}
