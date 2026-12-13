package com.shamar.videosaver

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import org.json.JSONArray
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** Turns a chat's saved messages into a plain text file (WhatsApp-export style) and shares it. */
object ChatExport {
    private val stamp = SimpleDateFormat("d/M/yyyy, h:mm a", Locale.ENGLISH)

    private fun label(m: org.json.JSONObject): String {
        val caption = m.optString("caption")
        return when (m.optString("kind", "text")) {
            "image" -> "<Photo>" + if (caption.isNotEmpty()) " $caption" else ""
            "video" -> "<Video>" + if (caption.isNotEmpty()) " $caption" else ""
            "audio" -> if (m.optBoolean("ptt")) "<Voice message>" else "<Audio>"
            "sticker" -> "<Sticker>"
            "document" -> "<File> " + m.optString("file")
            else -> m.optString("text")
        }
    }

    fun text(title: String, msgs: JSONArray, group: Boolean): String {
        val sb = StringBuilder()
        sb.append("Chat with ").append(title).append('\n')
        sb.append("Exported from VIDRO on ").append(stamp.format(Date())).append("\n\n")
        for (i in 0 until msgs.length()) {
            val m = msgs.optJSONObject(i) ?: continue
            val at = m.optLong("at")
            val who = when {
                m.optBoolean("fromMe") -> "You"
                group -> m.optString("who").ifEmpty { title }
                else -> title
            }
            val time = if (at > 0) stamp.format(Date(at)) else ""
            val lines = label(m).split('\n')
            sb.append('[').append(time).append("] ").append(who).append(": ").append(lines.first()).append('\n')
            for (extra in lines.drop(1)) sb.append(extra).append('\n')
        }
        return sb.toString()
    }

    private fun safe(name: String) = name.replace(Regex("[^\\p{L}\\p{N} ._-]"), "").trim().ifEmpty { "chat" }.take(40)
    private fun dir(c: Context) = File(c.cacheDir, "exports").apply { mkdirs() }

    fun writeText(c: Context, title: String, text: String): File {
        val f = File(dir(c), "WhatsApp chat with ${safe(title)}.txt")
        f.writeText(text)
        return f
    }

    /** Many chats in one .zip: one text file per chat. */
    fun writeZip(c: Context, files: List<Pair<String, String>>): File {
        val f = File(dir(c), "VIDRO all chats.zip")
        val used = HashSet<String>()
        ZipOutputStream(f.outputStream().buffered()).use { z ->
            for ((title, text) in files) {
                var n = safe(title); var k = 2
                while (!used.add(n)) { n = safe(title) + " " + k; k++ }
                z.putNextEntry(ZipEntry("$n.txt"))
                z.write(text.toByteArray(Charsets.UTF_8))
                z.closeEntry()
            }
        }
        return f
    }

    fun share(c: Context, f: File, mime: String) {
        val uri = FileProvider.getUriForFile(c, c.packageName + ".fileprovider", f)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        c.startActivity(Intent.createChooser(send, "Export chat").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
