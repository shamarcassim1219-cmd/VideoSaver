package com.shamar.videosaver

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec

/**
 * Flutter host. The "vidro/native" channel gives Dart the few things that must match the old Kotlin app
 * exactly: device id (so keys stay on the same phone), signing-cert hash and the ECDSA check.
 */
class MainActivity : FlutterActivity() {

    private var pendingMicResult: MethodChannel.Result? = null
    private var pendingGallery: MethodChannel.Result? = null
    private var pendingSongs: MethodChannel.Result? = null
    private val MIC_REQ = 51
    private val SONGS_REQ = 4178
    private val GALLERY_REQ = 4177

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == GALLERY_REQ) {
            pendingGallery?.success(Gallery.allowed(this))   // "only some photos" counts too
            pendingGallery = null
        }
        if (requestCode == SONGS_REQ) {
            pendingSongs?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            pendingSongs = null
        }
        if (requestCode == MIC_REQ) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingMicResult?.success(granted)
            pendingMicResult = null
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Update notifications: join the "updates" topic, and ask for notification permission on Android 13+.
        PushService.createChannels(this)
        if (PushService.enabled(this)) {
            PushService.subscribe()
            // asking for the token makes sure Firebase is up and registered; failures are visible in logcat ("ZanePush")
            try {
                com.google.firebase.messaging.FirebaseMessaging.getInstance().token.addOnCompleteListener { t ->
                    if (!t.isSuccessful) android.util.Log.w("ZanePush", "FCM token failed", t.exception)
                }
            } catch (e: Exception) { android.util.Log.w("ZanePush", "FCM not available", e) }
            // this phone's own topic: replies from the Local Team (Help chat, reports) come as notifications
            try { com.google.firebase.messaging.FirebaseMessaging.getInstance().subscribeToTopic("dev_" + deviceId(this)) } catch (e: Exception) { }
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 7)
        }
    }

    // android:launchMode="singleTop" (manifest) means a notification tap while the app is already
    // open/backgrounded reuses this Activity and delivers here instead of a fresh onCreate.
    // setIntent() keeps this.intent in sync so the "pendingRoute" check below sees the new extra.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        ZenNotify.appFront = true
        SteadyBridge.home(this)
        (getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager).cancel(ApkInstaller.DONE_ID)
    }

    override fun onPause() {
        ZenNotify.appFront = false
        super.onPause()
    }

    /** A Zen Chat profile link that opened the app: https://bot.zanebot.online/u/<id> (read once). */
    private fun linkRoute(): String? {
        val i = intent ?: return null
        val u = i.data ?: return null
        if (i.action != Intent.ACTION_VIEW || u.scheme != "https" || u.host != "bot.zanebot.online") return null
        val parts = u.pathSegments
        i.data = null
        if (parts.size != 2 || parts[0] != "u" || !Regex("[a-f0-9]{16}").matches(parts[1])) return null
        return "zen:u:" + parts[1]
    }

    private fun readShare(): Map<String, String>? {
        val i = intent ?: return null
        if (i.action != Intent.ACTION_SEND) return null
        val type = i.type ?: ""
        var out: Map<String, String>? = null
        if (type.startsWith("text/")) {
            val t = i.getStringExtra(Intent.EXTRA_TEXT)
            if (!t.isNullOrBlank()) out = mapOf("kind" to "text", "value" to t)
        } else if (type.startsWith("image/")) {
            val uri: android.net.Uri? = if (Build.VERSION.SDK_INT >= 33) {
                i.getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)
            } else {
                @Suppress("DEPRECATION") i.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri != null) {
                try {
                    val f = java.io.File(cacheDir, "share-" + System.currentTimeMillis() + ".jpg")
                    contentResolver.openInputStream(uri)?.use { ins -> f.outputStream().use { o -> ins.copyTo(o) } }
                    out = mapOf("kind" to "image", "value" to f.absolutePath)
                } catch (e: Exception) { }
            }
        }
        i.action = null
        i.removeExtra(Intent.EXTRA_TEXT)
        i.removeExtra(Intent.EXTRA_STREAM)
        return out
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Zane Music: the player itself is MusicService
        val music = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/music")
        music.setMethodCallHandler { call, result ->
            if (call.method == "localAsk") {
                val p = if (Build.VERSION.SDK_INT >= 33) "android.permission.READ_MEDIA_AUDIO" else "android.permission.READ_EXTERNAL_STORAGE"
                if (Build.VERSION.SDK_INT < 23 || checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED) result.success(true)
                else { pendingSongs?.success(false); pendingSongs = result; requestPermissions(arrayOf(p), SONGS_REQ) }
            } else MusicBridge.call(this, call, result)
        }
        io.flutter.plugin.common.EventChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/music/events").setStreamHandler(MusicBridge)
        // in-app updates: download is done in Dart, install here
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ms/update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "versionCode" -> result.success(versionCode())
                    "versionName" -> result.success(UpdateDownloader.versionName(this))
                    // where the small update of this phone is (reads the APK once: not on the screen's thread)
                    "smallUrl" -> {
                        val code = call.argument<Int>("code") ?: 0
                        val name = call.argument<String>("name") ?: ""
                        Thread { val u = UpdateDownloader.smallUrl(applicationContext, code, name); runOnUiThread { result.success(u) } }.start()
                    }
                    "cacheDir" -> result.success(cacheDir.absolutePath)
                    "keep" -> ChatStore.ask(this, call.argument<String>("what").orEmpty(), call.argument<String>("acc").orEmpty(), call.argument<String>("chat").orEmpty(), call.argument<String>("text").orEmpty()) { result.success(it) }
                    // which screen this launch/resume should jump to, set by a notification tap (see
                    // PushService.kt). Read once then cleared, so re-opening the app normally doesn't repeat it.
                    "pendingRoute" -> {
                        val r = intent?.getStringExtra("route") ?: linkRoute()
                        intent?.removeExtra("route")
                        result.success(r)
                    }
                    // a link or photo shared to Zanebot from another app (read once, then cleared)
                    "pendingShare" -> result.success(readShare())
                    // background download by Android itself (goes on while the app is closed)
                    "dlSchedule" -> { UpdateDownloader.schedule(this, call.argument<String>("api") ?: ""); result.success(true) }
                    "dlStart" -> result.success(UpdateDownloader.start(this, call.argument<String>("url") ?: "", call.argument<Int>("code") ?: 0,
                        call.argument<String>("name") ?: "", call.argument<Boolean>("metered") ?: false, call.argument<String>("url2") ?: ""))
                    "abi" -> result.success(android.os.Build.SUPPORTED_ABIS.firstOrNull() ?: "")
                    "dlStatus" -> result.success(UpdateDownloader.status(this))
                    "dlClear" -> { UpdateDownloader.clear(this); result.success(true) }
                    "canInstall" -> result.success(ApkInstaller.canInstall(this))
                    "openInstallSettings" -> { ApkInstaller.openInstallSettings(this); result.success(true) }
                    "verifyApk" -> result.success(verifyApk(call.argument<String>("path") ?: ""))
                    // Android 12+: installs without another question. The file is copied and checked beside the screen's thread.
                    "installSelf" -> {
                        val path = call.argument<String>("path") ?: ""
                        val code = call.argument<Int>("code") ?: 0
                        Thread {
                            val ok = try { code > 0 && verifyApk(path) && ApkInstaller.silent(applicationContext, path, code) } catch (e: Throwable) { false }
                            if (ok) UpdateDownloader.cancelNotification(applicationContext)
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "installState" -> result.success(ApkInstaller.state(this))
                    "install" -> {
                        // last guard: never install an APK that is not this app signed with our own key
                        if (!verifyApk(call.argument<String>("path") ?: "")) throw IllegalStateException("bad signature")
                        UpdateDownloader.cancelNotification(this)
                        ApkInstaller.install(this, call.argument<String>("path") ?: ""); result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("update", e.message, null)
            }
        }
        // Unity ads
        flutterEngine.platformViewsController.registry.registerViewFactory("zane/banner", BannerFactory(this))
        val ads = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/ads")
        UnityAdsBridge.channel = ads
        ads.setMethodCallHandler { call, result ->
            val placement = call.argument<String>("placement").orEmpty()
            try {
                when (call.method) {
                    "init" -> UnityAdsBridge.init(this, call.argument<String>("gameId").orEmpty(), call.argument<Boolean>("test") ?: true)
                    "load" -> UnityAdsBridge.load(this, placement)
                    "show" -> UnityAdsBridge.show(this, placement)
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(true)
            } catch (e: Exception) {
                result.error("ads", e.message, null)
            }
        }
        // video downloader: save to gallery, open, share
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/media").setMethodCallHandler { call, result ->
            val uri = call.argument<String>("uri") ?: ""
            val mime = call.argument<String>("mime") ?: "video/mp4"
            try {
                when (call.method) {
                    "save" -> result.success(MediaSaver.save(this, call.argument<String>("path") ?: "", call.argument<String>("name") ?: "video.mp4", mime))
                    "exists" -> result.success(MediaSaver.exists(this, uri))
                    "thumb" -> Gallery.run(this, result) { Gallery.small(applicationContext, uri, mime) }
                    "open" -> { MediaSaver.open(this, uri, mime); result.success(true) }
                    "share" -> { MediaSaver.share(this, uri, mime); result.success(true) }
                    "play" -> { MediaSaver.play(this, uri, mime); result.success(true) }
                    "zenSetup" -> {
                        ZenNotify.setup(this, call.argument<String>("key").orEmpty(), call.argument<String>("device").orEmpty(), call.argument<String>("server").orEmpty())
                        ZenNotify.cancelAll(this)
                        result.success(true)
                    }
                    // the photos of the phone, for a new status
                    "galleryAsk" -> {
                        if (Gallery.allowed(this)) result.success(true)
                        else {
                            pendingGallery?.success(false)
                            pendingGallery = result
                            requestPermissions(Gallery.permissions(), GALLERY_REQ)
                        }
                    }
                    "galleryList" -> Gallery.run(this, result) { Gallery.list(applicationContext) }
                    "galleryThumb" -> { val id = call.argument<String>("id").orEmpty(); Gallery.run(this, result) { Gallery.thumb(applicationContext, id) } }
                    "galleryPhoto" -> { val id = call.argument<String>("id").orEmpty(); Gallery.run(this, result) { Gallery.photo(applicationContext, id) } }
                    "zenHere" -> {
                        ZenNotify.here = call.argument<String>("chat").orEmpty()
                        if (ZenNotify.here.isNotEmpty()) ZenNotify.cancel(this, ZenNotify.here)
                        result.success(true)
                    }
                    "waSetup" -> {
                        WaNotify.setup(this, call.argument<String>("n").orEmpty(), call.argument<String>("key").orEmpty(), call.argument<String>("device").orEmpty(), call.argument<String>("server").orEmpty())
                        result.success(true)
                    }
                    "waHas" -> result.success(WaNotify.has(this, call.argument<String>("n").orEmpty()))
                    "fcmToken" -> try {
                        com.google.firebase.messaging.FirebaseMessaging.getInstance().token.addOnCompleteListener { t -> result.success(if (t.isSuccessful) t.result else "") }
                    } catch (e: Exception) { result.success("") }
                    "awake" -> result.success(Awake.state(this))
                    "awakeBattery" -> { Awake.battery(this); result.success(true) }
                    "awakeStart" -> { Awake.start(this); result.success(true) }
                    "waHere" -> {
                        WaNotify.open(this, call.argument<String>("chat").orEmpty())
                        result.success(true)
                    }
                    // no screenshots and no screen recording while a photo of Zen Chat is open
                    "secure" -> {
                        val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
                        if (call.argument<Boolean>("on") == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(true)
                    }
                    "notifGet" -> result.success(PushService.enabled(this))
                    "notifSet" -> { PushService.setEnabled(this, call.argument<Boolean>("on") ?: true, "dev_" + deviceId(this)); result.success(true) }
                    "screenOn" -> { if (call.argument<Boolean>("on") == true) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON); result.success(true) }
                    "shareText" -> { MediaSaver.shareText(this, call.argument<String>("text").orEmpty()); result.success(true) }
                    // download progress as a real notification (shade / lock screen), not just the in-app progress bar
                    "dlProgress" -> { DownloadNotifier.progress(this, call.argument<String>("title") ?: "Downloading", call.argument<Int>("pct") ?: -1); result.success(true) }
                    "dlDone" -> { DownloadNotifier.done(this, call.argument<String>("title") ?: "Download complete", call.argument<String>("text") ?: "Tap to open", uri, mime); result.success(true) }
                    "dlFailed" -> { DownloadNotifier.failed(this, call.argument<String>("title") ?: "Download failed", call.argument<String>("text") ?: "Tap to open the app and try again"); result.success(true) }
                    "dlCancel" -> { DownloadNotifier.cancel(this); result.success(true) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("media", e.message, null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vidro/native").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "deviceId" -> result.success(deviceId(this))
                    "deviceName" -> result.success(deviceName())
                    "osVersion" -> result.success("${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
                    "sim" -> result.success(simName())
                    "versionCode" -> result.success(versionCode())
                    "glyphs" -> {
                        // the emoji of the list that this phone's font can draw
                        val all = call.argument<List<String>>("all") ?: emptyList()
                        val p = android.graphics.Paint()
                        result.success(if (Build.VERSION.SDK_INT < 23) all else all.filter { p.hasGlyph(it) || p.hasGlyph(it.replace("\uFE0F", "")) })
                    }
                    "sigHash" -> result.success(sigHash())
                    "integrityFlags" -> result.success(integrityFlags())
                    "isOnline" -> result.success(isOnline())
                    "clipVideo" -> VideoClip.start(this, call.argument<String>("path") ?: "", (call.argument<Number>("start") ?: 0).toLong(), (call.argument<Number>("end") ?: 0).toLong(),
                        call.argument<Int>("side") ?: 640, call.argument<Int>("bitrate") ?: 650_000) { result.success(it) }
                    "jpeg" -> {
                        val b = android.graphics.Bitmap.createBitmap(call.argument<Int>("w") ?: 1, call.argument<Int>("h") ?: 1, android.graphics.Bitmap.Config.ARGB_8888)
                        b.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(call.argument<ByteArray>("rgba") ?: ByteArray(4)))
                        val o = java.io.ByteArrayOutputStream()
                        b.compress(android.graphics.Bitmap.CompressFormat.JPEG, call.argument<Int>("q") ?: 88, o)
                        b.recycle()
                        result.success(o.toByteArray())
                    }
                    "clipProgress" -> result.success(VideoClip.progress())
                    "clipCancel" -> { VideoClip.cancel(); result.success(true) }
                    "videoFrames" -> VideoClip.frames(call.argument<String>("path") ?: "", call.argument<Int>("count") ?: 8) { result.success(it) }
                    "oldKey" -> result.success(
                        getSharedPreferences("license", Context.MODE_PRIVATE).getString("key", "") ?: ""
                    )
                    "oldBot" -> {
                        val p = getSharedPreferences("vidro_bot", Context.MODE_PRIVATE)
                        result.success(
                            mapOf("number" to (p.getString("number", "") ?: ""), "token" to (p.getString("token", "") ?: ""))
                        )
                    }
                    "verify" -> result.success(
                        verify(
                            call.argument<String>("payload") ?: "",
                            call.argument<String>("sig") ?: "",
                            call.argument<String>("key") ?: ""
                        )
                    )
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native", e.message, null)
            }
        }
        // "Zonara is running" notification
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/running").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        RunningService.start(this, call.argument<String>("title") ?: "Zonara", call.argument<String>("text") ?: "Running")
                        result.success(true)
                    }
                    "stop" -> { RunningService.stop(this); result.success(true) }
                    "isRunning" -> result.success(RunningService.isRunning)
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.success(false)
            }
        }
        // SteadyNet
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/game").setMethodCallHandler { call, result ->
            try { GameBridge.call(this, call, result) } catch (e: Exception) { result.error("game", e.message, null) }
        }
        val steady = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/steady")
        steady.setMethodCallHandler { call, result ->
            try { SteadyBridge.call(this, call, result) } catch (e: Exception) { result.error("steady", e.message, null) }
        }
        SteadyBridge.lines(this, steady)
        // Voice Call Recorder tool
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zane/callrec").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "hasPermission" -> result.success(
                        checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                    )
                    "requestPermission" -> {
                        pendingMicResult = result
                        requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), MIC_REQ)
                    }
                    "start" -> {
                        val i = Intent(this, CallRecorderService::class.java)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    }
                    "stop" -> {
                        stopService(Intent(this, CallRecorderService::class.java))
                        result.success(true)
                    }
                    "isRunning" -> result.success(CallRecorderService.isRunning)
                    "list" -> {
                        val files = CallRecorderService.dir(this).listFiles()
                            ?.filter { it.isFile }
                            ?.sortedByDescending { it.lastModified() }
                            ?: emptyList()
                        val out = files.map { f ->
                            var durationMs = 0L
                            try {
                                val mmr = android.media.MediaMetadataRetriever()
                                mmr.setDataSource(f.absolutePath)
                                durationMs = mmr.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                                mmr.release()
                            } catch (e: Exception) { }
                            mapOf(
                                "name" to f.name,
                                "uri" to "content://com.shamar.videosaver.callrec/${f.name}",
                                "size" to f.length(),
                                "time" to f.lastModified(),
                                "durationMs" to durationMs
                            )
                        }
                        result.success(out)
                    }
                    "delete" -> {
                        val name = call.argument<String>("name") ?: ""
                        val f = java.io.File(CallRecorderService.dir(this), name)
                        result.success(f.isFile && f.delete())
                    }
                    "share" -> {
                        MediaSaver.share(this, "content://com.shamar.videosaver.callrec/${call.argument<String>("name") ?: ""}", "audio/mp4")
                        result.success(true)
                    }
                    "open" -> {
                        MediaSaver.open(this, "content://com.shamar.videosaver.callrec/${call.argument<String>("name") ?: ""}", "audio/mp4")
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("callrec", e.message, null)
            }
        }
    }

    /** Same formula as the old License.deviceId, so the server sees the same phone. */
    private fun deviceId(c: Context): String {
        val id = Settings.Secure.getString(c.contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown"
        val h = MessageDigest.getInstance("SHA-256").digest((id + c.packageName).toByteArray())
        return h.joinToString("") { "%02x".format(it) }.substring(0, 32)
    }

    private fun deviceName(): String =
        listOf(Build.MANUFACTURER, Build.MODEL).map { it.trim() }.filter { it.isNotEmpty() }.distinct()
            .joinToString(" ").take(80).ifBlank { "Android device" }

    private fun versionCode(): Int = try {
        val pi = packageManager.getPackageInfo(packageName, 0)
        if (Build.VERSION.SDK_INT >= 28) pi.longVersionCode.toInt() else @Suppress("DEPRECATION") pi.versionCode
    } catch (e: Exception) { 0 }

    /** Same as the old Tamper.sigHash: SHA-256 of the first signing certificate, upper-case hex. */
    @Suppress("DEPRECATION")
    private fun sigHash(): String = try {
        val sigs = if (Build.VERSION.SDK_INT >= 28) {
            val s = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo
            if (s == null) emptyList()
            else (if (s.hasMultipleSigners()) s.apkContentsSigners else s.signingCertificateHistory).toList()
        } else {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures?.toList() ?: emptyList()
        }
        sigs.firstOrNull()?.let { s ->
            MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02X".format(it) }
        } ?: ""
    } catch (e: Exception) { "" }

    /**
     * Best-effort tamper signals: a rooted device, a live Frida instrumentation session, or a debugger
     * attached to this process. None of these is proof either way - a determined attacker can hide all
     * three - so the server treats this as one more layer and never blocks on "root" alone, since plenty
     * of real users root their phone for unrelated reasons.
     */
    private fun integrityFlags(): String {
        val flags = mutableListOf<String>()
        if (isDeviceRooted()) flags.add("root")
        if (isFridaPresent()) flags.add("frida")
        if (android.os.Debug.isDebuggerConnected()) flags.add("debugger")
        return flags.joinToString(",")
    }

    /** The SIM card's carrier name (Dialog, Mobitel, ...), for picking the right V2Ray setup. Empty when there is no SIM. */
    private fun simName(): String = try {
        val tm = getSystemService(Context.TELEPHONY_SERVICE) as android.telephony.TelephonyManager
        tm.simOperatorName.ifBlank { tm.networkOperatorName ?: "" }
    } catch (e: Exception) { "" }

    private fun isDeviceRooted(): Boolean {
        val paths = arrayOf(
            "/system/app/Superuser.apk", "/sbin/su", "/system/bin/su", "/system/xbin/su",
            "/data/local/xbin/su", "/data/local/bin/su", "/system/sd/xbin/su",
            "/system/bin/failsafe/su", "/data/local/su", "/su/bin/su",
            "/sbin/magisk", "/system/bin/magisk"
        )
        if (paths.any { java.io.File(it).exists() }) return true
        if (Build.TAGS?.contains("test-keys") == true) return true
        val rootPkgs = arrayOf(
            "com.topjohnwu.magisk", "eu.chainfire.supersu", "com.noshufou.android.su",
            "com.koushikdutta.superuser", "com.thirdparty.superuser", "com.yellowes.su"
        )
        return rootPkgs.any { pkg ->
            try { packageManager.getPackageInfo(pkg, 0); true } catch (e: Exception) { false }
        }
    }

    /** Checks for Frida's default server port and the thread/library names it injects - no extra permission needed. */
    private fun isFridaPresent(): Boolean {
        try {
            java.io.BufferedReader(java.io.FileReader("/proc/self/maps")).use { r ->
                var line = r.readLine()
                while (line != null) {
                    if (line.contains("frida") || line.contains("gum-js-loop") || line.contains("linjector")) return true
                    line = r.readLine()
                }
            }
        } catch (e: Exception) { }
        return try {
            java.net.Socket().use { s -> s.connect(java.net.InetSocketAddress("127.0.0.1", 27042), 150); true }
        } catch (e: Exception) { false }
    }

    /** Security: the downloaded APK must be THIS app signed with our own key (see UpdateDownloader). */
    private fun verifyApk(path: String): Boolean = UpdateDownloader.verify(this, path)

    private fun isOnline(): Boolean = try {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork)
        caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    } catch (e: Exception) { true }

    private fun verify(payload: String, sigB64: String, keyB64: String): Boolean = try {
        val pk = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(Base64.decode(keyB64, Base64.DEFAULT)))
        val s = Signature.getInstance("SHA256withECDSA")
        s.initVerify(pk)
        s.update(payload.toByteArray())
        s.verify(rawToDer(Base64.decode(sigB64, Base64.DEFAULT)))
    } catch (e: Exception) { false }

    // WebCrypto gives r||s (64 bytes); Java wants DER.
    private fun rawToDer(raw: ByteArray): ByteArray {
        val half = raw.size / 2
        fun enc(b: ByteArray): ByteArray {
            var i = 0
            while (i < b.size - 1 && b[i] == 0.toByte()) i++
            var v = b.copyOfRange(i, b.size)
            if (v[0] < 0) v = byteArrayOf(0) + v
            return byteArrayOf(0x02, v.size.toByte()) + v
        }
        val r = enc(raw.copyOfRange(0, half))
        val s = enc(raw.copyOfRange(half, raw.size))
        return byteArrayOf(0x30, (r.size + s.size).toByte()) + r + s
    }
}
