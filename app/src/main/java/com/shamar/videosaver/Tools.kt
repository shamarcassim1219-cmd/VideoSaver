package com.shamar.videosaver

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import java.io.File
import kotlin.concurrent.thread

/** Video tools on a saved file, using the ffmpeg that comes with yt-dlp: WhatsApp status parts, smaller file, GIF. */
object Tools {
    private fun ffmpeg(c: Context, args: List<String>): Boolean {
        val bin = File(c.applicationInfo.nativeLibraryDir, "libffmpeg.so")
        val pkgs = File(c.noBackupFilesDir, "youtubedl-android/packages")
        val pb = ProcessBuilder(listOf(bin.absolutePath) + args).redirectErrorStream(true)
        pb.environment()["LD_LIBRARY_PATH"] = listOf("ffmpeg/usr/lib", "python/usr/lib").joinToString(":") { File(pkgs, it).absolutePath }
        val p = pb.start()
        p.inputStream.bufferedReader().use { r -> while (r.readLine() != null) { } }
        return p.waitFor() == 0
    }

    private fun save(c: Context, f: File, name: String, mime: String): Boolean = try {
        val v = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver/Edited")
        }
        val dst = c.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: throw Exception()
        try { f.inputStream().use { i -> c.contentResolver.openOutputStream(dst)!!.use { o -> i.copyTo(o) } } }
        catch (e: Exception) { try { c.contentResolver.delete(dst, null, null) } catch (x: Exception) { }; throw e }
        true
    } catch (e: Exception) { false }

    /** kind: "status" = 30-second parts, "small" = smaller file, "gif" = short GIF */
    fun run(a: Activity, src: Uri, name: String, kind: String, done: () -> Unit) {
        val base = name.substringBeforeLast('.').take(60)
        val wait = Toast.makeText(a, "Working... this can take a minute", Toast.LENGTH_LONG)
        wait.show()
        thread {
            val dir = File(a.cacheDir, "tools").apply { deleteRecursively(); mkdirs() }
            var msg: String
            try {
                YtDlp.prepare(a)
                val input = File(dir, "in." + name.substringAfterLast('.', "mp4"))
                a.contentResolver.openInputStream(src)!!.use { i -> input.outputStream().use { o -> i.copyTo(o) } }
                when (kind) {
                    "status" -> {
                        val ok = ffmpeg(a, listOf("-y", "-i", input.absolutePath, "-map", "0:v:0", "-map", "0:a?",
                            "-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-c:a", "aac", "-b:a", "128k",
                            "-force_key_frames", "expr:gte(t,n_forced*30)", "-f", "segment", "-segment_time", "30",
                            "-reset_timestamps", "1", File(dir, "part_%02d.mp4").absolutePath))
                        val parts = dir.listFiles { f -> f.name.startsWith("part_") }?.sortedBy { it.name } ?: emptyList()
                        var n = 0
                        parts.forEachIndexed { i, f -> if (save(a, f, "${base}_status_${i + 1}.mp4", "video/mp4")) n++ }
                        msg = if (ok && n > 0) "Saved $n parts in Downloads/VideoSaver/Edited" else "Could not make the parts"
                    }
                    "small" -> {
                        val out = File(dir, "small.mp4")
                        val ok = ffmpeg(a, listOf("-y", "-i", input.absolutePath, "-vf", "scale='min(720,iw)':-2",
                            "-c:v", "libx264", "-preset", "veryfast", "-crf", "28", "-c:a", "aac", "-b:a", "96k",
                            "-movflags", "+faststart", out.absolutePath))
                        msg = if (ok && out.length() > 0 && save(a, out, "${base}_small.mp4", "video/mp4"))
                            "Saved: %.1f MB to %.1f MB".format(input.length() / 1048576.0, out.length() / 1048576.0)
                        else "Could not make it smaller"
                    }
                    else -> {
                        val out = File(dir, "out.gif")
                        val ok = ffmpeg(a, listOf("-y", "-t", "6", "-i", input.absolutePath, "-vf",
                            "fps=12,scale=360:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
                            "-loop", "0", out.absolutePath))
                        msg = if (ok && out.length() > 0 && save(a, out, "$base.gif", "image/gif")) "GIF saved in Downloads/VideoSaver/Edited"
                        else "Could not make the GIF"
                    }
                }
            } catch (e: Exception) {
                msg = Err.APP
            }
            dir.deleteRecursively()
            a.runOnUiThread { wait.cancel(); Toast.makeText(a, msg, Toast.LENGTH_LONG).show(); done() }
        }
    }
}
