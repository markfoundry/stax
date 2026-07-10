package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "Spend trend" (4x2): a sparkline of this month's daily spend so far, plus
 * the month-over-month delta.
 *
 * RemoteViews has no live chart view, so the sparkline is a PNG rendered
 * off-screen by Flutter (see [HomeWidgetSparkline][spark]/home_widget's
 * `renderFlutterWidget`, called from `HomeWidgetService._syncSpendTrend`)
 * and saved to disk; `renderFlutterWidget`'s own `saveFile` step already
 * writes that file's path into this same SharedPreferences bridge under the
 * render key, so `trend_spark_4x2` below is that path, not raw image bytes.
 *
 * [spark]: lib/services/home_widget_sparkline.dart
 */
class SpendTrendWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_spend_trend).apply {
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

                bindSparkline(widgetData.getString("trend_spark_4x2", null))

                setTextViewText(
                    R.id.trend_amount,
                    widgetData.getString("trend_amount_text", "₹0 spent this month"),
                )
                bindTrendDelta(context, widgetData)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    /**
     * Loads the sparkline PNG [HomeWidgetService][hw] rendered and decodes
     * it into [R.id.spark_image] - hides the image rather than crashing if
     * it hasn't been rendered yet (e.g. the very first update, before any
     * sync has completed) or the file is missing/corrupt.
     *
     * [hw]: lib/services/home_widget_service.dart
     */
    private fun RemoteViews.bindSparkline(path: String?) {
        val bitmap = path?.let { BitmapFactory.decodeFile(it) }
        if (bitmap != null) {
            setImageViewBitmap(R.id.spark_image, bitmap)
            setViewVisibility(R.id.spark_image, View.VISIBLE)
        } else {
            setViewVisibility(R.id.spark_image, View.GONE)
        }
    }

    private fun RemoteViews.bindTrendDelta(context: Context, widgetData: SharedPreferences) {
        setTextViewText(
            R.id.trend_delta,
            widgetData.getString("trend_delta_text", "—"),
        )
        val colorRes = when (widgetData.getString("trend_direction", "flat")) {
            "up" -> R.color.stax_crit
            "down" -> R.color.stax_brand
            else -> R.color.stax_ink2
        }
        setInt(R.id.trend_delta, "setTextColor", context.getColor(colorRes))
    }
}
