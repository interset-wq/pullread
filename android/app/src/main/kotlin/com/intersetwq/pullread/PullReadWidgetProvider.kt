package com.intersetwq.pullread

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import kotlin.math.roundToInt

/** Home screen widget showing the current continue-reading item. */
class PullReadWidgetProvider : AppWidgetProvider() {
    companion object {
        const val PREFS = "pullread_widget"

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val component = ComponentName(context, PullReadWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            val views = buildViews(context)
            ids.forEach { manager.updateAppWidget(it, views) }
        }

        private fun buildViews(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_pullread)
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val header = prefs.getString("header", null)?.takeIf { it.isNotBlank() }
                ?: context.getString(R.string.widget_default_header)
            val title = prefs.getString("title", null)?.takeIf { it.isNotBlank() }
                ?: context.getString(R.string.widget_default_title)
            val subtitle = prefs.getString("subtitle", null)?.takeIf { it.isNotBlank() }
                ?: context.getString(R.string.widget_default_subtitle)
            val progress = prefs.getFloat("progress", -1f)
            val action = prefs.getString("action", "continue")?.takeIf { it.isNotBlank() }
                ?: "continue"

            views.setTextViewText(R.id.widget_header, header)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            if (progress in 0f..1f) {
                views.setViewVisibility(R.id.widget_progress, View.VISIBLE)
                views.setProgressBar(R.id.widget_progress, 1000, (progress * 1000).roundToInt(), false)
            } else {
                views.setViewVisibility(R.id.widget_progress, View.INVISIBLE)
            }

            val intent = Intent(context, MainActivity::class.java).apply {
                this.action = NativeIntegrationBridge.ACTION_SHORTCUT
                putExtra(NativeIntegrationBridge.EXTRA_SHORTCUT_ID, action)
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val pending = PendingIntent.getActivity(context, 0, intent, flags)
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            return views
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val views = buildViews(context)
        appWidgetIds.forEach { appWidgetManager.updateAppWidget(it, views) }
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        updateAll(context)
    }
}
