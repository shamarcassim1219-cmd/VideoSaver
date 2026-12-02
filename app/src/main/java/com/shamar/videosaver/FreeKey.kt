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
 * ends at midnight (Sri Lanka time). One key per phone per day. The Game ID, placement and the
 * number of ads come from the server (admin panel -> Free keys), so no rebuild is needed.
 */
object FreeKey {
    class Info(
        val enabled: Boolean, val ads: Int, val gameId: String, val placement: String,
        val test: Boolean, val claimed: Boolean, val capped: Boolean, val key: String,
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

    private companion object { @Volatile var inited = false }
    private var shown = 0
    private var retries = 0
    private var over = false

    private fun alive() = !over && !activity.isFinishing && !activity.isDestroyed

    private fun end(ok: Boolean, msg: String) {
        if (over) return
        over = true
        finished(ok, msg)
    }

    fun begin() {
        progress(0, info.ads)
        if (inited) { next(); return }
        UnityAds.initialize(activity.applicationContext, info.gameId, info.test, object : IUnityAdsInitializationListener {
            override fun onInitializationComplete() { inited = true; ui.post { if (alive()) next() } }
            override fun onInitializationFailed(error: UnityAds.UnityAdsInitializationError?, message: String?) {
                ui.post { end(false, "Ads could not start. Check your internet and try again.") }
            }
        })
    }

    private fun next() {
        if (!alive()) return
        if (shown >= info.ads) { end(true, ""); return }
        UnityAds.load(info.placement, object : IUnityAdsLoadListener {
            override fun onUnityAdsAdLoaded(placementId: String?) { ui.post { show() } }
            override fun onUnityAdsFailedToLoad(placementId: String?, error: UnityAds.UnityAdsLoadError?, message: String?) {
                ui.post { retryOrFail() }
            }
        })
    }

    private fun retryOrFail() {
        if (!alive()) return
        retries++
        if (retries > 3) { end(false, "No ad is available right now. Please try again in a few minutes."); return }
        ui.postDelayed({ next() }, 2500)
    }

    private fun show() {
        if (!alive()) return
        UnityAds.show(activity, info.placement, UnityAdsShowOptions(), object : IUnityAdsShowListener {
            override fun onUnityAdsShowFailure(placementId: String?, error: UnityAds.UnityAdsShowError?, message: String?) {
                ui.post { retryOrFail() }
            }
            override fun onUnityAdsShowStart(placementId: String?) {}
            override fun onUnityAdsShowClick(placementId: String?) {}
            override fun onUnityAdsShowComplete(placementId: String?, state: UnityAds.UnityAdsShowCompletionState?) {
                ui.post {
                    if (state == UnityAds.UnityAdsShowCompletionState.COMPLETED) {
                        shown++
                        retries = 0
                        if (alive()) { progress(shown, info.ads); next() }
                    } else {
                        end(false, "Please watch the whole ad to get the free key.")
                    }
                }
            }
        })
    }
}
