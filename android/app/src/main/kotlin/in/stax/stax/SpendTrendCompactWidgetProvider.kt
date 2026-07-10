package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "Spend trend", compact (2x2): the same daily-spend sparkline as
 * [SpendTrendWidgetProvider], smaller and without the "vs last month"
 * suffix. See that class's doc comment for how the sparkline bitmap gets
 * here; [bindBitmapOrHide] is the shared decode step.
 */
class SpendTrendCompactWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_spend_trend_compact).apply {
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

                bindBitmapOrHide(R.id.spark_image, widgetData.getString("trend_spark_2x2", null))

                setTextViewText(
                    R.id.trend_amount,
                    widgetData.getString("trend_amount_short_text", "₹0"),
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
