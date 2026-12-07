package com.shamar.videosaver

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Home screen widget: "Paste & download" reads the copied link and opens the download page; "Vidro" opens the app. */
class PasteWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val paste = PendingIntent.getActivity(c, 61,
            Intent(c, BubbleClipActivity::class.java).putExtra("auto_best", false).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(c, 62, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        for (id in ids) {
            val v = RemoteViews(c.packageName, R.layout.widget_paste)
            v.setOnClickPendingIntent(R.id.w_paste, paste)
            v.setOnClickPendingIntent(R.id.w_logo, open)
            m.updateAppWidget(id, v)
        }
    }
}
