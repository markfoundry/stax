package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "This Month", compact (2x2): spent amount, a mini spent-vs-budget bar,
 * and one "pct · left" line - the square compaction of [ThisMonthWidgetProvider]
 * for when there isn't room for its category chips or quick-add pill.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service.dart) - this class only ever displays
 * them, it never formats currency or does budget math itself.
 */
class ThisMonthCompactWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_this_month_compact).apply {
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

                setTextViewText(
                    R.id.spent_value,
                    widgetData.getString("spent_this_month_text", "₹0"),
                )
                setProgressBar(
                    R.id.progress_bar,
                    100,
                    widgetData.getInt("budget_progress_pct", 0),
                    false,
                )
                setTextViewText(
                    R.id.budget_percent,
                    widgetData.getString("budget_percent_text", "—"),
                )

                val overBudget = widgetData.getBoolean("over_budget", false)
                setTextViewText(
                    R.id.left_compact,
                    widgetData.getString("left_compact_text", "No data"),
                )
                setInt(
                    R.id.left_compact,
                    "setTextColor",
                    context.getColor(if (overBudget) R.color.stax_crit else R.color.stax_ink2),
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
