package com.shamar.videosaver

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionListener
import android.speech.RecognitionService
import android.speech.SpeechRecognizer

/**
 * Android lets only the phone's assistant app switch Airplane mode (Settings.ACTION_VOICE_CONTROL_AIRPLANE_MODE). When the person chooses Zonara
 * as the "Digital assistant app", SteadyNet can make a stuck line new again. Nothing is listened to and nothing on the screen is read.
 */
class SteadyAssist : VoiceInteractionService() {
    companion object {
        @Volatile var me: SteadyAssist? = null
        const val FLY = "fly"
        private const val ALERT = "steady_alert"
        private const val ALERT_ID = 777006
        fun airplane(c: Context) = Settings.Global.getInt(c.contentResolver, Settings.Global.AIRPLANE_MODE_ON, 0) == 1
        fun allowed(c: Context) = try { VoiceInteractionService.isActiveService(c, ComponentName(c, SteadyAssist::class.java)) } catch (_: Exception) { false }
    }

    private val main = Handler(Looper.getMainLooper())
    private var busy = false

    override fun onReady() {
        super.onReady()
        me = this
        // the phone or the app was closed in the middle, and Airplane mode is still on because of us: off again
        if (Steady.prefs(this).getBoolean("flying", false)) { if (airplane(this)) off { } else fly(false) }
    }
    override fun onShutdown() { me = null; super.onShutdown() }
    override fun onDestroy() { me = null; super.onDestroy() }

    private fun fly(on: Boolean) = Steady.prefs(this).edit().putBoolean("flying", on).commit()
    private fun ask(on: Boolean) = try { showSession(Bundle().apply { putBoolean(FLY, on) }, 0) } catch (e: Exception) { android.util.Log.w("SteadyNet", "session", e) }

    /** Asks until Airplane mode is [want]; [done] with what came of it. */
    private fun make(want: Boolean, ms: Long, done: (Boolean) -> Unit) {
        val end = SystemClock.elapsedRealtime() + ms
        var asked = 0L
        val r = object : Runnable {
            override fun run() {
                val t = SystemClock.elapsedRealtime()
                if (airplane(this@SteadyAssist) == want) return done(true)
                if (t > end) return done(false)
                if (t - asked > 3000) { asked = t; ask(want) }
                main.postDelayed(this, 200)
            }
        }
        r.run()
    }

    private fun off(done: (Boolean) -> Unit) = make(false, 20_000) { ok ->
        if (ok) fly(false) else alert()
        done(ok)
    }

    /** Airplane mode on, three seconds, off. On the main thread. */
    fun refresh(done: (Boolean) -> Unit) {
        if (busy || airplane(this)) return done(false)
        busy = true
        fly(true)
        make(true, 7000) { on ->
            if (!on) {
                // it may still come a moment later: then it goes off again at once
                main.postDelayed({ if (airplane(this)) off { busy = false; done(it) } else { fly(false); busy = false; done(false) } }, 1500)
            } else main.postDelayed({ off { ok -> busy = false; done(ok) } }, 3000)
        }
    }

    /** It could not be switched off again: the person has to know, at once. */
    private fun alert() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel(ALERT, "SteadyNet alerts", NotificationManager.IMPORTANCE_HIGH))
            @Suppress("DEPRECATION") val b = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this, ALERT) else android.app.Notification.Builder(this)
            nm.notify(ALERT_ID, b.setSmallIcon(R.drawable.ic_stat_msbot).setContentTitle("Turn off Airplane mode").setContentText("Tap here and switch it off.").setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(this, 75, Intent(Settings.ACTION_AIRPLANE_MODE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)).build())
        } catch (_: Exception) {}
    }
}

class SteadySessions : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession = SteadySession(this)
}

class SteadySession(private val c: Context) : VoiceInteractionSession(c) {
    private val main = Handler(Looper.getMainLooper())
    private val away = Runnable { try { finish() } catch (_: Exception) {} }

    override fun onPrepareShow(args: Bundle?, flags: Int) { if (Build.VERSION.SDK_INT >= 26) setUiEnabled(false) }   // nothing is drawn over the screen

    override fun onShow(args: Bundle?, flags: Int) {
        super.onShow(args, flags)
        main.removeCallbacks(away)
        try {
            if (args?.containsKey(SteadyAssist.FLY) == true) {
                startVoiceActivity(Intent(Settings.ACTION_VOICE_CONTROL_AIRPLANE_MODE).putExtra(Settings.EXTRA_AIRPLANE_MODE_ENABLED, args.getBoolean(SteadyAssist.FLY)))
                main.postDelayed(away, 2000)
            } else {   // the person called the assistant: Zonara opens
                c.startActivity(Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                away.run()
            }
        } catch (e: Exception) { android.util.Log.w("SteadyNet", "assist", e); away.run() }
    }
}

/** An assistant app must name a speech service, and other apps may then be sent here: everything is handed on to the phone's own one. */
class SteadySpeech : RecognitionService() {
    private var own: SpeechRecognizer? = null
    override fun onStartListening(i: Intent, back: Callback) {
        try {
            val x = packageManager.queryIntentServices(Intent(SERVICE_INTERFACE), 0).map { it.serviceInfo }.filter { it.packageName != packageName }
                .minByOrNull { if (it.packageName.startsWith("com.google")) 0 else 1 } ?: return back.error(SpeechRecognizer.ERROR_CLIENT)
            own?.destroy()
            own = SpeechRecognizer.createSpeechRecognizer(this, ComponentName(x.packageName, x.name)).apply {
                setRecognitionListener(object : RecognitionListener {
                    private fun t(f: () -> Unit) { try { f() } catch (_: Exception) {} }
                    override fun onReadyForSpeech(p: Bundle?) = t { back.readyForSpeech(p ?: Bundle()) }
                    override fun onBeginningOfSpeech() = t { back.beginningOfSpeech() }
                    override fun onRmsChanged(v: Float) = t { back.rmsChanged(v) }
                    override fun onBufferReceived(b: ByteArray?) = t { back.bufferReceived(b ?: ByteArray(0)) }
                    override fun onEndOfSpeech() = t { back.endOfSpeech() }
                    override fun onError(e: Int) = t { back.error(e) }
                    override fun onResults(r: Bundle?) = t { back.results(r ?: Bundle()) }
                    override fun onPartialResults(r: Bundle?) = t { back.partialResults(r ?: Bundle()) }
                    override fun onEvent(e: Int, p: Bundle?) {}
                })
                startListening(i)
            }
        } catch (_: Exception) { try { back.error(SpeechRecognizer.ERROR_CLIENT) } catch (_: Exception) {} }
    }
    override fun onStopListening(back: Callback) { try { own?.stopListening() } catch (_: Exception) {} }
    override fun onCancel(back: Callback) { try { own?.cancel() } catch (_: Exception) {} }
    override fun onDestroy() { try { own?.destroy() } catch (_: Exception) {}; own = null; super.onDestroy() }
}
