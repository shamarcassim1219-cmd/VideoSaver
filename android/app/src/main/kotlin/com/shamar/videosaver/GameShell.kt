package com.shamar.videosaver

import android.content.Context
import android.os.Binder
import android.os.IBinder
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.InputDevice
import android.view.InputEvent
import android.view.MotionEvent
import java.util.concurrent.TimeUnit
import kotlin.system.exitProcess

/**
 * The part of Game Mode that runs with the rights of Shizuku (the "shell" of Android), in a process of its own. Shizuku starts it
 * only after the person said yes there. It runs the few commands of GameAccess and plays macros; it never goes to the internet.
 */
@Suppress("unused")
class GameShell() : Binder() {
    constructor(c: Context) : this()   // newer versions of Shizuku ask for this one

    companion object {
        const val EXEC = 1
        const val PLAY = 2
        const val STOP = 3
        const val LIFE = 4
        const val READ = 5
        const val UNDO = 6
        const val BLOCKED = 7
        private const val DESTROY = 16777115   // Shizuku says goodbye with this
    }

    @Volatile private var undo = ""
    @Volatile private var run = 0
    @Volatile private var busy = false
    @Volatile private var blocked = false

    override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
        when (code) {
            EXEC -> { val t = sh(data.readString() ?: ""); reply?.writeNoException(); reply?.writeString(t) }
            PLAY -> { val t = data.readString() ?: ""; val again = data.readInt() == 1; play(t, again); reply?.writeNoException() }
            STOP -> { run++; reply?.writeNoException() }
            UNDO -> { undo = data.readString() ?: ""; reply?.writeNoException() }
            // the app was closed by the phone in the middle of a game: what was changed goes back
            LIFE -> { data.readStrongBinder()?.linkToDeath({ bye() }, 0); reply?.writeNoException() }
            READ -> { val p = pipe(data.readString() ?: ""); reply?.writeNoException(); if (p == null) reply?.writeInt(0) else { reply?.writeInt(1); p.writeToParcel(reply!!, android.os.Parcelable.PARCELABLE_WRITE_RETURN_VALUE) } }
            BLOCKED -> { reply?.writeNoException(); reply?.writeInt(if (blocked) 1 else 0) }
            DESTROY -> { reply?.writeNoException(); bye() }
            else -> return super.onTransact(code, data, reply, flags)
        }
        return true
    }

    private fun bye() {
        run++
        if (undo.isNotEmpty()) sh(undo)
        exitProcess(0)
    }

    private fun sh(cmd: String): String = try {
        val p = ProcessBuilder("sh", "-c", cmd).redirectErrorStream(true).start()
        p.outputStream.close()
        val killer = Thread { try { if (!p.waitFor(9, TimeUnit.SECONDS)) p.destroyForcibly() } catch (_: Exception) {} }.apply { isDaemon = true; start() }
        val t = p.inputStream.bufferedReader().use { it.readText() }
        killer.join(200)
        if (t.length > 200_000) t.substring(0, 200_000) else t
    } catch (e: Exception) { "error: ${e.message}" }

    private fun pipe(cmd: String): ParcelFileDescriptor? = try {
        val (a, b) = ParcelFileDescriptor.createPipe()
        Thread {
            try {
                val p = ProcessBuilder("sh", "-c", cmd).start()
                ParcelFileDescriptor.AutoCloseOutputStream(b).use { out -> p.inputStream.use { it.copyTo(out) } }
                p.destroy()
            } catch (_: Exception) { try { b.close() } catch (_: Exception) {} }
        }.start()
        a
    } catch (_: Exception) { null }

    // ---- touches ----
    private class T(val at: Long, val act: Int, val id: Int, val x: Float, val y: Float)

    /** "ms,act,finger,x,y" for each touch: act 0 = down, 1 = up, 2 = move. One at a time; a new one stops the old one. */
    private fun play(script: String, again: Boolean) {
        val l = script.split(';').mapNotNull { s -> val p = s.split(','); if (p.size != 5) null else try { T(p[0].toLong(), p[1].toInt(), p[2].toInt(), p[3].toFloat(), p[4].toFloat()) } catch (_: Exception) { null } }
        if (l.isEmpty()) return
        val me = ++run; blocked = false
        Thread {
            while (busy) Thread.sleep(4)
            busy = true
            val on = LinkedHashMap<Int, FloatArray>()
            var down = 0L
            try {
                var rounds = 0
                do {
                    val start = SystemClock.uptimeMillis()
                    for (t in l) {
                        val wait = start + t.at - SystemClock.uptimeMillis()
                        if (wait > 0) Thread.sleep(wait)
                        if (me != run) break
                        when (t.act) {
                            0 -> { if (on.isEmpty()) down = SystemClock.uptimeMillis(); on[t.id] = floatArrayOf(t.x, t.y); send(on, if (on.size == 1) MotionEvent.ACTION_DOWN else pointer(MotionEvent.ACTION_POINTER_DOWN, on, t.id), down) }
                            2 -> on[t.id]?.let { it[0] = t.x; it[1] = t.y; send(on, MotionEvent.ACTION_MOVE, down) }
                            1 -> if (on.containsKey(t.id)) { send(on, if (on.size == 1) MotionEvent.ACTION_UP else pointer(MotionEvent.ACTION_POINTER_UP, on, t.id), down); on.remove(t.id) }
                        }
                    }
                    if (me == run && again) Thread.sleep(60)
                } while (again && me == run && ++rounds < 2000)
                if (on.isNotEmpty()) send(on, MotionEvent.ACTION_CANCEL, down)   // stopped in the middle
            } catch (e: Throwable) { blocked = true; android.util.Log.w("ZonaraGame", "play", e) }
            busy = false
        }.start()
    }
    private fun pointer(act: Int, on: LinkedHashMap<Int, FloatArray>, id: Int) = act or (on.keys.indexOf(id) shl MotionEvent.ACTION_POINTER_INDEX_SHIFT)

    private fun send(on: LinkedHashMap<Int, FloatArray>, act: Int, down: Long) {
        val p = on.keys.map { k -> MotionEvent.PointerProperties().apply { id = k; toolType = MotionEvent.TOOL_TYPE_FINGER } }.toTypedArray()
        val c = on.values.map { v -> MotionEvent.PointerCoords().apply { x = v[0]; y = v[1]; pressure = 1f; size = 1f } }.toTypedArray()
        val e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), act, p.size, p, c, 0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
        inject(e)
        e.recycle()
    }

    private val manager: Any? by lazy {
        for (n in listOf("android.hardware.input.InputManagerGlobal", "android.hardware.input.InputManager")) try { return@lazy Class.forName(n).getDeclaredMethod("getInstance").apply { isAccessible = true }.invoke(null) } catch (_: Throwable) {}
        null
    }
    private val method by lazy { manager?.javaClass?.methods?.firstOrNull { it.name == "injectInputEvent" && it.parameterTypes.size == 2 && it.parameterTypes[0] == InputEvent::class.java } }
    private fun inject(e: InputEvent) { if (method?.invoke(manager, e, 0) == null) { blocked = true; android.util.Log.w("ZonaraGame", "no way to send a touch") } }
}
