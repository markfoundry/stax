package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "This Month" (4x2): spend so far this month, a slim spent-vs-budget bar,
 * and how much is left.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service.dart) via the home_widget plugin's
 * SharedPreferences bridge - this class only ever displays them, it never
 * formats currency or does budget math itself.
 */
class ThisMonthWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_this_month).apply {
                // Tap anywhere on the widget to open the app.
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

                setTextViewText(
                    R.id.spent_value,
                    widgetData.getString("spent_this_month_text", "₹0"),
                )
                setTextViewText(
                    R.id.spent_vs_budget,
                    widgetData.getString("spent_vs_budget_text", "No budget set"),
                )
                setProgressBar(
                    R.id.progress_bar,
                    100,
                    widgetData.getInt("budget_progress_pct", 0),
                    false,
                )

                val overBudget = widgetData.getBoolean("over_budget", false)
                setTextViewText(
                    R.id.left_text,
                    widgetData.getString("left_text", "Open Stax to sync"),
                )
                setInt(
                    R.id.left_text,
                    "setTextColor",
                    context.getColor(if (overBudget) R.color.stax_crit else R.color.stax_ink2),
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
