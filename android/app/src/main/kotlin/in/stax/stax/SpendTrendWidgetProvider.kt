package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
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
 * [bindBitmapOrHide] (shared with [SpendTrendCompactWidgetProvider]) does
 * the actual decode.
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

                bindBitmapOrHide(R.id.spark_image, widgetData.getString("trend_spark_4x2", null))

                setTextViewText(
                    R.id.trend_amount,
                    widgetData.getString("trend_amount_text", "₹0 spent this month"),
                )
                setTextViewText(
                    R.id.trend_delta,
                    widgetData.getString("trend_delta_text", "—"),
                )
                setInt(
                    R.id.trend_delta,
                    "setTextColor",
                    context.trendDirectionColor(widgetData.getString("trend_direction", "flat")),
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
