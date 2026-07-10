package `in`.stax.stax

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * "Budget ring" (2x2): percent of the overall monthly budget used, plus how
 * much is left, in a compact ring.
 *
 * RemoteViews has no way to sweep an arc to an arbitrary runtime angle (no
 * custom View/Canvas drawing runs in a widget's host process), so the ring
 * is [res/drawable/ring_arc_*.xml] - 11 pre-drawn arc vector drawables in
 * 10% steps - with [arcDrawableFor] picking the nearest one. The exact
 * percentage is still shown precisely as text in the center; only the ring
 * graphic itself is stepped.
 */
class BudgetRingWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_budget_ring).apply {
                // Tap anywhere on the widget to open the app.
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)

                setImageViewResource(
                    R.id.ring_arc,
                    arcDrawableFor(widgetData.getInt("budget_progress_pct", 0)),
                )
                setTextViewText(
                    R.id.ring_percent,
                    widgetData.getString("ring_percent_text", "—"),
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

    /**
     * Rounds to the nearest 10% and maps to one of the pre-drawn
     * `ring_arc_*` drawables. Written as explicit branches (rather than
     * `Resources.getIdentifier`) so R8's resource shrinker can see every
     * drawable is actually referenced and won't strip them from a release
     * build.
     */
    private fun arcDrawableFor(percent: Int): Int {
        val step = (percent.coerceIn(0, 100) + 5) / 10 * 10
        return when (step) {
            0 -> R.drawable.ring_arc_0
            10 -> R.drawable.ring_arc_10
            20 -> R.drawable.ring_arc_20
            30 -> R.drawable.ring_arc_30
            40 -> R.drawable.ring_arc_40
            50 -> R.drawable.ring_arc_50
            60 -> R.drawable.ring_arc_60
            70 -> R.drawable.ring_arc_70
            80 -> R.drawable.ring_arc_80
            90 -> R.drawable.ring_arc_90
            else -> R.drawable.ring_arc_100
        }
    }
}
