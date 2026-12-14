package com.shamar.videosaver

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File

/** Saves downloaded videos to the gallery (Movies/Zanebot) and opens / shares them. */
object MediaSaver {
    private fun collection(mime: String): Uri = when {
        mime.startsWith("image/") -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        mime.startsWith("audio/") -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        else -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
    }

    private fun folder(mime: String) = when {
        mime.startsWith("image/") -> Environment.DIRECTORY_PICTURES
        mime.startsWith("audio/") -> Environment.DIRECTORY_MUSIC
        else -> Environment.DIRECTORY_MOVIES
    }

    /** Copies [path] into the gallery and returns its content:// address. The temp file is deleted. */
    fun save(a: Activity, path: String, name: String, mime: String): String {
        val src = File(path)
        require(src.isFile) { "File missing" }
        val r = a.contentResolver
        val uri: Uri
        if (Build.VERSION.SDK_INT >= 29) {
            val v = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, folder(mime) + "/Zanebot")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            uri = r.insert(collection(mime), v) ?: error("Could not save")
            r.openOutputStream(uri)!!.use { out -> src.inputStream().use { it.copyTo(out) } }
            r.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } else {
            if (Build.VERSION.SDK_INT >= 23 && a.checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                a.requestPermissions(arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE), 9)
                error("permission")
            }
            @Suppress("DEPRECATION")
            val dir = File(Environment.getExternalStoragePublicDirectory(folder(mime)), "Zanebot").apply { mkdirs() }
            val dst = File(dir, name)
            src.copyTo(dst, overwrite = true)
            val v = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                @Suppress("DEPRECATION")
                put(MediaStore.MediaColumns.DATA, dst.absolutePath)
            }
            uri = r.insert(collection(mime), v) ?: Uri.fromFile(dst)
        }
        src.delete()
        return uri.toString()
    }

    fun exists(a: Activity, uri: String): Boolean = try {
        a.contentResolver.openFileDescriptor(Uri.parse(uri), "r")?.use { true } ?: false
    } catch (_: Exception) { false }

    fun open(a: Activity, uri: String, mime: String) {
        a.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(uri), mime)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    /** Streams a video from the server: a video player if there is one, else the browser. */
    fun play(a: Activity, url: String, mime: String) {
        val u = Uri.parse(url)
        try {
            a.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(u, mime).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: android.content.ActivityNotFoundException) {
            a.startActivity(Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    fun shareText(a: Activity, text: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        a.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    fun share(a: Activity, uri: String, mime: String) {
        val send = Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, Uri.parse(uri))
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        a.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
