package com.shamar.videosaver

import android.content.ComponentName
import android.content.Context
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.os.ParcelFileDescriptor
import rikka.shizuku.Shizuku
import java.util.concurrent.Executors

/** Game Mode's way to Shizuku. Without it everything here says "no" and the rest of Game Mode works on. */
object GameAccess {
    const val APP = "moe.shizuku.privileged.api"
    private val main = Handler(Looper.getMainLooper())
    val work = Executors.newSingleThreadExecutor()
    @Volatile private var shell: IBinder? = null
    private var binding = 0L
    private val life = Binder()
    private val waiting = ArrayList<(Boolean) -> Unit>()

    fun installed(c: Context) = try { c.packageManager.getPackageInfo(APP, 0); true } catch (_: Exception) { false }
    private fun runs() = try { Shizuku.pingBinder() && !Shizuku.isPreV11() } catch (_: Throwable) { false }
    private fun allowed() = try { Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED } catch (_: Throwable) { false }

    /** none = not installed, stopped = not started, ask = the person has to say yes there, ready. */
    fun state(c: Context): String = when {
        runs() -> if (allowed()) "ready" else "ask"
        installed(c) -> "stopped"
        else -> "none"
    }
    val ready get() = shell?.isBinderAlive == true

    fun ask() { try { if (runs() && !allowed()) Shizuku.requestPermission(4711) } catch (_: Throwable) {} }

    private val line = object : ServiceConnection {
        override fun onServiceConnected(n: ComponentName?, b: IBinder?) {
            binding = 0
            if (b == null || !b.pingBinder()) return tell(false)
            shell = b
            send(GameShell.LIFE) { it.writeStrongBinder(life) }
            tell(true)
        }
        override fun onServiceDisconnected(n: ComponentName?) { shell = null; binding = 0 }
    }
    private fun tell(ok: Boolean) { val l = ArrayList(waiting); waiting.clear(); l.forEach { it(ok) } }

    /** Connects once; [done] with true when commands can be run. On the main thread. */
    fun connect(c: Context, done: (Boolean) -> Unit = {}) {
        if (ready) return done(true)
        if (!runs() || !allowed()) return done(false)
        waiting.add(done)
        val now = System.currentTimeMillis()
        if (now - binding < 8000) return
        binding = now
        try {
            val a = Shizuku.UserServiceArgs(ComponentName(c.packageName, GameShell::class.java.name)).daemon(false).processNameSuffix("game").debuggable(false).version(c.packageManager.getPackageInfo(c.packageName, 0).let { @Suppress("DEPRECATION") it.versionCode })
            Shizuku.bindUserService(a, line)
            main.postDelayed({ if (!ready && binding == now) { binding = 0; tell(false) } }, 8000)
        } catch (e: Throwable) { android.util.Log.w("ZonaraGame", "connect", e); binding = 0; tell(false) }
    }

    private fun <T> call(code: Int, put: (Parcel) -> Unit, take: (Parcel) -> T): T? {
        val b = shell ?: return null
        val d = Parcel.obtain(); val r = Parcel.obtain()
        return try { put(d); if (!b.transact(code, d, r, 0)) null else { r.readException(); take(r) } } catch (e: Exception) { android.util.Log.w("ZonaraGame", "call $code: ${e.message}"); null } finally { d.recycle(); r.recycle() }
    }
    private fun send(code: Int, put: (Parcel) -> Unit) = call(code, put) { true } ?: false

    /** Not on the main thread. null = no access. */
    fun sh(cmd: String): String? = call(GameShell.EXEC, { it.writeString(cmd) }) { it.readString() ?: "" }
    /** Beside the screen; [done] comes back on the main thread. */
    fun sh(cmd: String, done: (String?) -> Unit) { work.execute { val t = sh(cmd); main.post { done(t) } } }
    fun read(cmd: String): ParcelFileDescriptor? = call(GameShell.READ, { it.writeString(cmd) }) { if (it.readInt() == 1) ParcelFileDescriptor.CREATOR.createFromParcel(it) else null }
    fun play(script: String, again: Boolean) = send(GameShell.PLAY) { it.writeString(script); it.writeInt(if (again) 1 else 0) }
    /** The phone refused the touches (Xiaomi has a switch of its own for it). */
    fun blocked() = call(GameShell.BLOCKED, { }) { it.readInt() == 1 } ?: false
    fun stop() = send(GameShell.STOP) { }
    fun undo(cmd: String) = send(GameShell.UNDO) { it.writeString(cmd) }
}
