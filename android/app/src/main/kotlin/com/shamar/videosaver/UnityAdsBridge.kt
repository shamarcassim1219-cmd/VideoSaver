package com.shamar.videosaver

import android.app.Activity
import android.content.Context
import android.view.View
import android.widget.FrameLayout
import com.unity3d.ads.IUnityAdsInitializationListener
import com.unity3d.ads.IUnityAdsLoadListener
import com.unity3d.ads.IUnityAdsShowListener
import com.unity3d.ads.UnityAds
import com.unity3d.ads.UnityAdsShowOptions
import com.unity3d.services.banners.BannerErrorInfo
import com.unity3d.services.banners.BannerView
import com.unity3d.services.banners.UnityBannerSize
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Unity Ads (official Android SDK) for the Flutter side, channel "zane/ads":
 *   init {gameId, test}  load {placement}  show {placement}
 * Events go back to Dart as "event" {type, placement}: ready, loaded, loadFailed, done, showFailed.
 * Banners are a platform view "zane/banner" with creation params {placement}.
 */
object UnityAdsBridge {
    var channel: MethodChannel? = null

    private fun event(a: Activity, type: String, placement: String = "") =
        a.runOnUiThread { channel?.invokeMethod("event", mapOf("type" to type, "placement" to placement)) }

    fun init(a: Activity, gameId: String, test: Boolean) {
        if (UnityAds.isInitialized()) return event(a, "ready")
        UnityAds.initialize(a.applicationContext, gameId, test, object : IUnityAdsInitializationListener {
            override fun onInitializationComplete() = event(a, "ready")
            override fun onInitializationFailed(error: UnityAds.UnityAdsInitializationError?, message: String?) = event(a, "initFailed")
        })
    }

    fun load(a: Activity, placement: String) {
        UnityAds.load(placement, object : IUnityAdsLoadListener {
            override fun onUnityAdsAdLoaded(placementId: String?) = event(a, "loaded", placementId ?: placement)
            override fun onUnityAdsFailedToLoad(placementId: String?, error: UnityAds.UnityAdsLoadError?, message: String?) =
                event(a, "loadFailed", placementId ?: placement)
        })
    }

    fun show(a: Activity, placement: String) {
        UnityAds.show(a, placement, UnityAdsShowOptions(), object : IUnityAdsShowListener {
            override fun onUnityAdsShowFailure(placementId: String?, error: UnityAds.UnityAdsShowError?, message: String?) =
                event(a, "showFailed", placementId ?: placement)
            override fun onUnityAdsShowStart(placementId: String?) = event(a, "started", placementId ?: placement)
            override fun onUnityAdsShowClick(placementId: String?) {}
            override fun onUnityAdsShowComplete(placementId: String?, state: UnityAds.UnityAdsShowCompletionState?) =
                event(a, "done", placementId ?: placement)
        })
    }
}

/** 320x50 banner shown inside the Flutter screen. */
class BannerFactory(private val activity: Activity) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val placement = ((args as? Map<*, *>)?.get("placement") as? String).orEmpty()
        val box = FrameLayout(activity)
        val banner = BannerView(activity, placement, UnityBannerSize(320, 50))
        banner.setListener(object : BannerView.Listener() {
            override fun onBannerFailedToLoad(bannerAdView: BannerView?, errorInfo: BannerErrorInfo?) {}
        })
        box.addView(banner, FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, android.view.Gravity.CENTER))
        banner.load()
        return object : PlatformView {
            override fun getView(): View = box
            override fun dispose() { try { banner.destroy() } catch (_: Exception) {} }
        }
    }
}
