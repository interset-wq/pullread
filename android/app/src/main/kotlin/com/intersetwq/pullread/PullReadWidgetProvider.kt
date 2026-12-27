package com.intersetwq.pullread

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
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
            val cta = prefs.getString("cta", null)?.takeIf { it.isNotBlank() }
                ?: context.getString(R.string.widget_default_cta)
            val progress = prefs.getFloat("progress", -1f)
            val action = prefs.getString("action", "continue")?.takeIf { it.isNotBlank() }
                ?: "continue"

            val baseColor = parseColor(prefs.getString("coverBase", null), 0xFF1F6F54.toInt())
            val secondColor = parseColor(prefs.getString("coverSecond", null), 0xFF15523E.toInt())
            val accentColor = parseColor(prefs.getString("coverAccent", null), 0xFFF5B301.toInt())
            val initial = prefs.getString("coverInitial", null)?.takeIf { it.isNotBlank() }
                ?: title.trim().firstOrNull()?.uppercase()

            views.setImageViewBitmap(
                R.id.widget_cover,
                buildCoverBitmap(context, title, baseColor, secondColor, accentColor, initial ?: "?"),
            )
            views.setTextViewText(R.id.widget_header, header)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            views.setTextViewText(R.id.widget_cta, cta)
            if (progress in 0f..1f) {
                views.setViewVisibility(R.id.widget_progress, View.VISIBLE)
                views.setProgressBar(R.id.widget_progress, 1000, (progress * 1000).roundToInt(), false)
            } else {
                views.setViewVisibility(R.id.widget_progress, View.GONE)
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

        private fun parseColor(raw: String?, fallback: Int): Int {
            if (raw.isNullOrBlank()) return fallback
            return try {
                Color.parseColor(raw)
            } catch (_: Exception) {
                fallback
            }
        }

        private fun buildCoverBitmap(
            context: Context,
            title: String,
            base: Int,
            second: Int,
            accent: Int,
            initial: String,
        ): Bitmap {
            val density = context.resources.displayMetrics.density
            val width = (120 * density).roundToInt().coerceAtLeast(1)
            val height = (160 * density).roundToInt().coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val w = width.toFloat()
            val h = height.toFloat()
            val radius = 12f * density
            val bounds = RectF(0f, 0f, w, h)
            val clip = Path().apply {
                addRoundRect(bounds, radius, radius, Path.Direction.CW)
            }
            canvas.save()
            canvas.clipPath(clip)

            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.shader = LinearGradient(
                0f,
                0f,
                w,
                h,
                intArrayOf(base, second),
                null,
                Shader.TileMode.CLAMP,
            )
            canvas.drawRect(0f, 0f, w, h, paint)

            paint.shader = null
            paint.color = Color.argb(18, 255, 255, 255)
            canvas.drawCircle(w * 0.86f, h * 0.14f, w * 0.31f, paint)

            paint.color = accent
            val barHeight = 2.6f * density
            canvas.drawRoundRect(
                RectF(w * 0.09f, h * 0.075f, w * 0.31f, h * 0.075f + barHeight),
                barHeight / 2f,
                barHeight / 2f,
                paint,
            )

            val initialPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(30, 255, 255, 255)
                textSize = w * 0.56f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.RIGHT
            }
            canvas.drawText(initial.take(2), w * 0.93f, h * 0.97f, initialPaint)

            val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = w * 0.135f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                setShadowLayer(1.5f * density, 0f, 1f * density, Color.argb(90, 0, 0, 0))
            }
            val safeTitle = title.trim().ifEmpty { "Untitled" }
            val layout = StaticLayout.Builder.obtain(
                safeTitle,
                0,
                safeTitle.length,
                titlePaint,
                (w * 0.82f).roundToInt(),
            )
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setIncludePad(false)
                .setLineSpacing(0f, 1.12f)
                .setMaxLines(3)
                .setEllipsize(TextUtils.TruncateAt.END)
                .build()
            canvas.save()
            canvas.translate(w * 0.09f, h - layout.height - h * 0.08f)
            layout.draw(canvas)
            canvas.restore()
            canvas.restore()

            val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.8f * density
                color = Color.argb(45, 0, 0, 0)
            }
            canvas.drawRoundRect(bounds, radius, radius, border)
            return bitmap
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
