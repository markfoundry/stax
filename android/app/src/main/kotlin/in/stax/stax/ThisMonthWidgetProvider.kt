package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "This Month" (4x2): spend so far this month, a slim spent-vs-budget bar,
 * how much is left, a quick-add pill, and the top-3 category split.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service.dart) via the home_widget plugin's
 * SharedPreferences bridge - this class only ever displays them, it never
 * formats currency or does budget math itself. The spent amount and
 * category split are pushed whether or not an overall budget exists, so
 * this widget always has real content instead of just an empty bar.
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
                // Root opens Home; the pill carries stax://add, which
                // AppShell routes to Add (see lib/state/widget_launch.dart).
                // A different data URI keeps the two PendingIntents distinct.
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
                setOnClickPendingIntent(
                    R.id.quick_add,
                    HomeWidgetLaunchIntent.getActivity(
                        context,
                        MainActivity::class.java,
                        Uri.parse("stax://add"),
                    ),
                )

                setTextViewText(
                    R.id.spent_value,
                    widgetData.getString("spent_this_month_text", "₹0"),
                )
                val over = widgetData.getBoolean("over_budget", false)
                setTextViewText(
                    R.id.spent_vs_budget,
                    widgetData.getString("spent_vs_budget_text", "No budget set"),
                )
                setInt(
                    R.id.spent_vs_budget,
                    "setTextColor",
                    context.getColor(if (over) R.color.stax_crit else R.color.stax_ink3),
                )
                // Over budget: full crit bar plus an alert icon, not text alone.
                setProgressBar(
                    R.id.progress_bar,
                    100,
                    widgetData.getInt("budget_progress_pct", 0),
                    false,
                )
                setViewVisibility(R.id.progress_bar, if (over) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.progress_bar_over, if (over) View.VISIBLE else View.GONE)
                setViewVisibility(R.id.over_icon, if (over) View.VISIBLE else View.GONE)

                setTextViewText(
                    R.id.left_text,
                    widgetData.getString("left_text", "Open Stax to sync"),
                )
                setInt(R.id.left_text, "setTextColor", context.overBudgetColor(over))

                bindCategoryChip(
                    widgetData,
                    slot = 1,
                    count = widgetData.getInt("category_count", 0),
                    nameId = R.id.mini_cat_1_name,
                    pctId = R.id.mini_cat_1_pct,
                    dotId = R.id.mini_cat_1_dot,
                    rowId = R.id.mini_cat_1,
                )
                bindCategoryChip(
                    widgetData,
                    slot = 2,
                    count = widgetData.getInt("category_count", 0),
                    nameId = R.id.mini_cat_2_name,
                    pctId = R.id.mini_cat_2_pct,
                    dotId = R.id.mini_cat_2_dot,
                    rowId = R.id.mini_cat_2,
                )
                bindCategoryChip(
                    widgetData,
                    slot = 3,
                    count = widgetData.getInt("category_count", 0),
                    nameId = R.id.mini_cat_3_name,
                    pctId = R.id.mini_cat_3_pct,
                    dotId = R.id.mini_cat_3_dot,
                    rowId = R.id.mini_cat_3,
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    /**
     * Shows/hides and binds one of the three mini-category chips: visible
     * only while [slot] is within [count] (how many categories actually
     * had spend this month - 0, 1, 2 or 3), so a month with fewer than 3
     * spending categories doesn't show blank or stale chips.
     */
    private fun RemoteViews.bindCategoryChip(
        widgetData: SharedPreferences,
        slot: Int,
        count: Int,
        nameId: Int,
        pctId: Int,
        dotId: Int,
        rowId: Int,
    ) {
        if (slot > count) {
            setViewVisibility(rowId, View.GONE)
            return
        }
        setViewVisibility(rowId, View.VISIBLE)
        setTextViewText(nameId, widgetData.getString("category_${slot}_name", ""))
        setTextViewText(pctId, widgetData.getString("category_${slot}_pct_text", ""))

        val colorHex = widgetData.getString("category_${slot}_color", null)
        if (colorHex != null) {
            try {
                setInt(dotId, "setColorFilter", Color.parseColor(colorHex))
            } catch (_: IllegalArgumentException) {
                // Malformed hex from the DB - leave the dot at its default
                // tint rather than crashing the widget's onUpdate.
            }
        }
    }
}
