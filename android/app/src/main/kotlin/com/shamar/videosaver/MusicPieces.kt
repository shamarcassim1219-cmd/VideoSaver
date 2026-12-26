package com.shamar.videosaver

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import java.io.EOFException
import java.io.IOException

/**
 * The sound of a song in small pieces, one after the other. YouTube slows a long one down, and a piece that does not come is asked for
 * again on a new line, or at a new address, without the player noticing it.
 */
@OptIn(UnstableApi::class)
class MusicPieces(private val brisk: DataSource.Factory, private val http: DataSource.Factory) : DataSource {
    private val ears = ArrayList<TransferListener>()
    private var spec: DataSpec? = null
    private var now: DataSource? = null
    private var found: MusicStreams.Found? = null
    private var at = 0L         // the next byte
    private var end = -1L       // -1: not known, then it is one piece
    private var pieceEnd = 0L
    private var bad = 0

    override fun addTransferListener(l: TransferListener) { ears.add(l) }
    override fun getUri(): Uri? = spec?.uri

    private fun id(s: DataSpec) = s.uri.lastPathSegment ?: ""
    private fun low(s: DataSpec) = s.key?.endsWith("-low") == true

    override fun open(s: DataSpec): Long {
        spec = s
        at = s.position
        bad = 0
        val f = MusicStreams.find(id(s), low(s))
        found = f
        end = if (s.length != C.LENGTH_UNSET.toLong()) at + s.length else if (f.bytes >= at && f.bytes > 0) f.bytes else -1L
        if (end == at) return 0
        while (true) try { return piece() } catch (e: IOException) { again(e) }
    }

    /** Opens the piece that begins at [at]. Gives how much there is up to the end. */
    private fun piece(): Long {
        close(now); now = null
        val f = found!!
        val n = if (end < 0) C.LENGTH_UNSET.toLong() else minOf(if (at == 0L) 384L shl 10 else 1024L shl 10, end - at)
        val d = (if (bad == 0) brisk else http).createDataSource()
        ears.forEach { d.addTransferListener(it) }
        now = d
        val got = d.open(DataSpec.Builder().setUri(Uri.parse(f.url)).setPosition(at).setLength(n).build())
        pieceEnd = if (end < 0) -1L else at + n
        return if (end >= 0) end - at else if (got == C.LENGTH_UNSET.toLong()) got else got.also { end = at + it; pieceEnd = end }
    }

    /** After a fault: wait a moment, then a new line or a new address. The fourth one in a row is told to the player. */
    private fun again(e: IOException) {
        if (Thread.currentThread().isInterrupted || e is java.io.InterruptedIOException && e !is java.net.SocketTimeoutException && e.message != "timeout") throw e
        val s = spec ?: throw e
        if (++bad > 3 || MusicStreams.refused(e) || MusicStreams.never(e)) throw e
        android.util.Log.w("ZaneMusic", "piece ${id(s)} $at: ${e.message}")
        if (e is HttpDataSource.InvalidResponseCodeException) {
            MusicStreams.forget(id(s))
            val f = MusicStreams.find(id(s), low(s))
            if (f.bytes != found?.bytes) throw e   // another file: the player begins anew
            found = f
        } else MusicStreams.net.connectionPool.evictAll()
        try { Thread.sleep(250L * bad) } catch (x: InterruptedException) { Thread.currentThread().interrupt(); throw java.io.InterruptedIOException() }
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        if (len == 0) return 0
        while (true) {
            if (end in 0..at) return C.RESULT_END_OF_INPUT
            try {
                val d = now
                if (d == null || (pieceEnd in 0..at)) { piece(); continue }
                val n = d.read(b, off, if (pieceEnd >= 0) minOf(len.toLong(), pieceEnd - at).toInt() else len)
                if (n == C.RESULT_END_OF_INPUT) { if (end < 0) return n; throw EOFException("short piece") }
                at += n
                if (n > 0) bad = 0
                return n
            } catch (e: IOException) {
                close(now); now = null
                again(e)
            }
        }
    }

    private fun close(d: DataSource?) { try { d?.close() } catch (_: IOException) {} }

    override fun close() {
        close(now)
        now = null
        spec = null
    }
}
