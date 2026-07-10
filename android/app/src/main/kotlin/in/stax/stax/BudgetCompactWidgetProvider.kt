package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "Compact" (2x1): how much of the overall monthly budget is used and how
 * much is left, as plain text - no ring, no bitmap. Always the overall
 * (categoryId == null) budget, the same one [ThisMonthWidgetProvider]'s bar
 * is scoped to, never a per-category budget.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service.dart) - this class only ever displays
 * them, it never formats currency or does budget math itself.
 */
class BudgetCompactWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_budget_compact).apply {
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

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
