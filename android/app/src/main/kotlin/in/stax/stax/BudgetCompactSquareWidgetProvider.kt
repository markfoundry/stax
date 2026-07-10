package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "Compact", 2x2 variant: the same overall-budget percent/left readout as
 * [BudgetCompactWidgetProvider], plus a progress bar now that there's a
 * square's worth of room.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service.dart) - this class only ever displays
 * them, it never formats currency or does budget math itself.
 */
class BudgetCompactSquareWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_budget_compact_square).apply {
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

                setTextViewText(
                    R.id.budget_percent,
                    widgetData.getString("budget_percent_text", "—"),
                )
                setProgressBar(
                    R.id.progress_bar,
                    100,
                    widgetData.getInt("budget_progress_pct", 0),
                    false,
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
