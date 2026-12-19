package com.shamar.videosaver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONObject

/**
 * Downloads that have not finished, kept on the phone. When the app is closed by an update (or the phone
 * stops it), they start again by themselves: right after the update, or the next time the app opens.
 * yt-dlp keeps the part already downloaded, so they go on from where they stopped.
 */
object Pending {
    @Volatile private var restored = false
    private fun sp(c: Context) = c.getSharedPreferences("pending_dl", Context.MODE_PRIVATE)
    private fun key(u: String, sel: String) = u + "|" + sel

    @Synchronized private fun read(c: Context): JSONObject = try { JSONObject(sp(c).getString("all", "{}") ?: "{}") } catch (e: Exception) { JSONObject() }
    @Synchronized private fun write(c: Context, j: JSONObject) = sp(c).edit().putString("all", j.toString()).commit()

    @Synchronized fun add(c: Context, u: String, sel: String, label: String, audio: Boolean) {
        val j = read(c)
        j.put(key(u, sel), JSONObject().put("u", u).put("s", sel).put("l", label).put("a", audio))
        write(c, j)
    }

    @Synchronized fun remove(c: Context, u: String, sel: String) {
        val j = read(c)
        if (j.has(key(u, sel))) { j.remove(key(u, sel)); write(c, j) }
    }

    /** Links already downloaded (floating button, copy link, paste page): the app does not offer them again from the clipboard. */
    @Synchronized fun markHandled(c: Context, u: String) {
        val list = (sp(c).getString("handled", "") ?: "").split('\n').filter { it.isNotBlank() && it != u }.takeLast(60) + u
        sp(c).edit().putString("handled", list.joinToString("\n")).apply()
    }

    @Synchronized fun isHandled(c: Context, u: String) =
        (sp(c).getString("handled", "") ?: "").split('\n').any { it == u || it.trimEnd('/') == u.trimEnd('/') }

    /** Once per app start: hands every unfinished download to the background downloader. */
    fun resumeAll(c: Context) {
        if (restored) return
        restored = true
        val j = synchronized(this) { read(c) }
        val keys = j.keys().asSequence().toList()
        if (keys.isEmpty()) return
        for (k in keys) {
            val o = j.optJSONObject(k) ?: continue
            try {
                QuickDownloadService.start(c, o.optString("u"), force = true,
                    selector = o.optString("s"), label = o.optString("l"), audio = o.optBoolean("a"))
            } catch (e: Exception) { }
        }
    }
}

/** Android sends this right after Vidro was updated: unfinished downloads go on in the background. */
class ResumeReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == Intent.ACTION_MY_PACKAGE_REPLACED || i.action == Intent.ACTION_BOOT_COMPLETED) {
            Pending.resumeAll(c)
            BubbleService.ensure(c)
        }
    }
}
