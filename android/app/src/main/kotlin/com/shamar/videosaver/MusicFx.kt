package com.shamar.videosaver

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** What is chosen on the Sound page. Read by the players' sound threads, written by the main one: a new object every time. */
class Fx(
    val on: Boolean = false,
    val eq: FloatArray = FloatArray(5),     // dB at 60, 230, 910, 3600, 14000 Hz
    val bass: Float = 0f,                   // dB
    val reverb: Float = 0f,                 // 0..1
    val orbit: Boolean = false,             // 8D: the sound goes round the head
    val rpm: Float = 8f,
    val level: Boolean = false,             // every song about equally loud
) {
    companion object { @Volatile var now = Fx() }
}

/** The effects themselves, on 16 bit sound. One for each player (they keep the sound that is still ringing). */
@OptIn(UnstableApi::class)
class FxProcessor : BaseAudioProcessor() {
    /** AutoMix: the song that goes out loses its bass, so that two basses do not fight. */
    @Volatile var thin = false

    private class Band { var b0 = 1f; var b1 = 0f; var b2 = 0f; var a1 = 0f; var a2 = 0f; val x1 = FloatArray(2); val x2 = FloatArray(2); val y1 = FloatArray(2); val y2 = FloatArray(2)
        fun run(x: Float, c: Int): Float { val y = b0 * x + b1 * x1[c] + b2 * x2[c] - a1 * y1[c] - a2 * y2[c]; x2[c] = x1[c]; x1[c] = x; y2[c] = y1[c]; y1[c] = y; return y }
        fun set(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) { this.b0 = (b0 / a0).toFloat(); this.b1 = (b1 / a0).toFloat(); this.b2 = (b2 / a0).toFloat(); this.a1 = (a1 / a0).toFloat(); this.a2 = (a2 / a0).toFloat() }
        fun peak(f: Double, q: Double, db: Double, rate: Double) { val a = 10.0.pow(db / 40); val w = 2 * PI * f / rate; val al = sin(w) / (2 * q); set(1 + al * a, -2 * cos(w), 1 - al * a, 1 + al / a, -2 * cos(w), 1 - al / a) }
        fun shelf(f: Double, db: Double, rate: Double) { val a = 10.0.pow(db / 40); val w = 2 * PI * f / rate; val c = cos(w); val al = sin(w) / 2 * sqrt(2.0); val s = 2 * sqrt(a) * al
            set(a * ((a + 1) - (a - 1) * c + s), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - s), (a + 1) + (a - 1) * c + s, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - s) }
        fun high(f: Double, rate: Double) { val w = 2 * PI * f / rate; val c = cos(w); val al = sin(w) / 1.414; set((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al) }
    }
    private class Comb(n: Int, val back: Float) { val b = FloatArray(n); var i = 0; var low = 0f
        fun run(x: Float): Float { val y = b[i]; low = y * .72f + low * .28f; b[i] = x + low * back; if (++i == b.size) i = 0; return y } }
    private class Pass(n: Int) { val b = FloatArray(n); var i = 0
        fun run(x: Float): Float { val y = b[i]; val o = y - x * .5f; b[i] = x + y * .5f; if (++i == b.size) i = 0; return o } }

    private var rate = 44100.0
    private var ch = 2
    private var made: Fx? = null
    private var bands = emptyArray<Band>()
    private val cut = Band()
    private var combs = emptyArray<Array<Comb>>()
    private var passes = emptyArray<Array<Pass>>()
    private val late = FloatArray(256); private var li = 0     // a few samples kept, for the ear that is further away
    private var turn = 0.0
    private var farL = 0f; private var farR = 0f
    private var power = 0.02f; private var gain = 1f

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT || inputAudioFormat.channelCount !in 1..2) return AudioProcessor.AudioFormat.NOT_SET
        return AudioProcessor.AudioFormat(inputAudioFormat.sampleRate, 2, C.ENCODING_PCM_16BIT)
    }

    private fun build(fx: Fx) {
        rate = inputAudioFormat.sampleRate.toDouble(); ch = inputAudioFormat.channelCount
        val f = doubleArrayOf(60.0, 230.0, 910.0, 3600.0, 14000.0)
        val l = ArrayList<Band>()
        for (i in 0 until 5) if (abs(fx.eq[i]) > .1f && f[i] < rate / 2.2) l.add(Band().apply { peak(f[i], .9, fx.eq[i].toDouble().coerceIn(-12.0, 12.0), rate) })
        if (fx.bass > .1f) l.add(Band().apply { shelf(110.0, fx.bass.toDouble().coerceIn(0.0, 12.0), rate) })
        bands = l.toTypedArray()
        cut.high(260.0, rate)
        val k = rate / 44100
        combs = Array(2) { c -> intArrayOf(1557, 1617, 1491, 1422).map { Comb(((it + c * 23) * k * 1.6).toInt(), .82f) }.toTypedArray() }
        passes = Array(2) { c -> intArrayOf(225, 556).map { Pass(((it + c * 23) * k).toInt()) }.toTypedArray() }
        made = fx
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val fx = Fx.now
        if (made !== fx) build(fx)
        val frames = inputBuffer.remaining() / (2 * ch)
        val out = replaceOutputBuffer(frames * 4)
        val work = fx.on || fx.level || thin
        val step = 2 * PI * fx.rpm / 60 / rate
        // louder bands must not make the whole song break up
        val room = if (!fx.on) 1f else 10f.pow(-(maxOf(0f, fx.eq.max(), fx.bass * .7f)) / 20f * .6f)
        for (n in 0 until frames) {
            var l = inputBuffer.short / 32768f
            var r = if (ch == 2) inputBuffer.short / 32768f else l
            if (work) {
                if (fx.level) {
                    power += ((l * l + r * r) * .5f - power) * .000012f
                    gain += ((.17f / sqrt(power + 1e-6f)).coerceIn(.45f, 2.2f) - gain) * .00004f
                    l *= gain; r *= gain
                }
                if (thin) { l = cut.run(l, 0); r = cut.run(r, 1) }
                if (fx.on) {
                    l *= room; r *= room
                    for (b in bands) { l = b.run(l, 0); r = b.run(r, 1) }
                    if (fx.orbit) {
                        turn += step; if (turn > 2 * PI) turn -= 2 * PI
                        val mid = (l + r) * .5f; val side = (l - r) * .5f
                        val x = sin(turn).toFloat(); val z = cos(turn).toFloat()     // x: left..right, z: in front..behind
                        late[li] = mid
                        val away = (abs(x) * .00062 * rate).toInt().coerceAtMost(late.size - 1)
                        val old = late[(li - away + late.size) % late.size]
                        li = (li + 1) % late.size
                        val gl = sqrt((1f - x * .86f) * .5f); val gr = sqrt((1f + x * .86f) * .5f)
                        var a = (if (x > 0) old else mid) * gl * 1.35f + side * .35f * gl
                        var b = (if (x < 0) old else mid) * gr * 1.35f - side * .35f * gr
                        // behind the head, and on the far ear, the high sounds are weaker
                        val dl = .25f + .75f * (if (z < 0) 1f + z * .55f else 1f) * (if (x > 0) 1f - x * .45f else 1f)
                        val dr = .25f + .75f * (if (z < 0) 1f + z * .55f else 1f) * (if (x < 0) 1f + x * .45f else 1f)
                        farL += (a - farL) * dl; farR += (b - farR) * dr
                        a = farL; b = farR
                        l = a; r = b
                    }
                    if (fx.reverb > .01f) {
                        val s = (l + r) * .11f
                        var wl = 0f; var wr = 0f
                        for (c in combs[0]) wl += c.run(s)
                        for (c in combs[1]) wr += c.run(s)
                        for (p in passes[0]) wl = p.run(wl)
                        for (p in passes[1]) wr = p.run(wr)
                        l = l * (1f - fx.reverb * .35f) + wl * fx.reverb * .9f
                        r = r * (1f - fx.reverb * .35f) + wr * fx.reverb * .9f
                    }
                }
                l = soft(l); r = soft(r)
            }
            out.putShort((l * 32767f).toInt().coerceIn(-32768, 32767).toShort())
            out.putShort((r * 32767f).toInt().coerceIn(-32768, 32767).toShort())
        }
        out.flip()
    }

    /** Too loud is rounded off instead of cut. */
    private fun soft(x: Float): Float { val a = abs(x); if (a <= .8f) return x; val y = .8f + .2f * (1f - 1f / (1f + (a - .8f) * 5f)); return if (x < 0) -y else y }

    override fun onReset() { made = null; turn = 0.0; farL = 0f; farR = 0f }
}
