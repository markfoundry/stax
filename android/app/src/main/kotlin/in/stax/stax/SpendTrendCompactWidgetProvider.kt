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
 * "Spend trend", compact (2x2): the same daily-spend sparkline as
 * [SpendTrendWidgetProvider], smaller and without the "vs last month"
 * suffix. See that class's doc comment for how the sparkline bitmap gets
 * here.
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

                val path = widgetData.getString("trend_spark_2x2", null)
                val bitmap = path?.let { BitmapFactory.decodeFile(it) }
                if (bitmap != null) {
                    setImageViewBitmap(R.id.spark_image, bitmap)
                    setViewVisibility(R.id.spark_image, View.VISIBLE)
                } else {
                    setViewVisibility(R.id.spark_image, View.GONE)
                }

                setTextViewText(
                    R.id.trend_amount,
                    widgetData.getString("trend_amount_short_text", "₹0"),
                )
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
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
