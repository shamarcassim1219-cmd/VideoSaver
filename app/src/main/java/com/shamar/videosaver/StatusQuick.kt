package com.shamar.videosaver

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore

/**
 * Floating button while a WhatsApp status is open: the status just viewed (the newest file WhatsApp saved in its
 * status folder) is saved to Downloads/VideoSaver/Status. Uses the folder access given once in Status saver.
 */
object StatusQuick {
    fun isWhatsApp(pkg: String?) = pkg == "com.whatsapp" || pkg == "com.whatsapp.w4b"

    /** "ok", "noaccess" (Status saver was never allowed) or "none" (nothing found). Background thread only. */
    fun saveViewed(c: Context, pkg: String): String {
        val src = if (pkg == "com.whatsapp.w4b") "biz" else "wa"
        val tree = c.getSharedPreferences("vidro", Context.MODE_PRIVATE).getString("status_tree_$src", null) ?: return "noaccess"
        val t = Uri.parse(tree)
        class F(val uri: Uri, val name: String, val mime: String, val mod: Long)
        val list = ArrayList<F>()
        try {
            val kids = DocumentsContract.buildChildDocumentsUriUsingTree(t, DocumentsContract.getTreeDocumentId(t))
            c.contentResolver.query(kids, arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_LAST_MODIFIED
            ), null, null, null)?.use { cur ->
                while (cur.moveToNext()) {
                    val mime = cur.getString(2) ?: continue
                    if (!(mime.startsWith("image/") || mime.startsWith("video/"))) continue
                    list.add(F(DocumentsContract.buildDocumentUriUsingTree(t, cur.getString(0)), cur.getString(1) ?: "status", mime, cur.getLong(3)))
                }
            } ?: return "noaccess"
        } catch (e: SecurityException) { return "noaccess" } catch (e: Exception) { return "none" }
        // the status on screen is the one WhatsApp fetched last
        val f = list.maxByOrNull { it.mod } ?: return "none"
        return try {
            val v = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, f.name)
                put(MediaStore.Downloads.MIME_TYPE, f.mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VideoSaver/Status")
            }
            val dst = c.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v) ?: return "none"
            try { c.contentResolver.openInputStream(f.uri)!!.use { i -> c.contentResolver.openOutputStream(dst)!!.use { o -> i.copyTo(o) } } }
            catch (e: Exception) { try { c.contentResolver.delete(dst, null, null) } catch (x: Exception) { }; throw e }
            "ok"
        } catch (e: Exception) { "none" }
    }
}
