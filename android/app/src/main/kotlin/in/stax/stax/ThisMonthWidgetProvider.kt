package `in`.stax.stax

import android.content.SharedPreferences
import android.graphics.Color
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "This Month" (4x2): the month, spend so far, a slim spent-vs-budget bar,
 * how much is left, a quick-add pill, and as many of the top-3 category
 * split rows as the widget's height allows.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service_io.dart) via the home_widget plugin's
 * SharedPreferences bridge - this class only ever displays them, it never
 * formats currency or does budget math itself. The spent amount and
 * category split are pushed whether or not an overall budget exists, so
 * this widget always has real content instead of just an empty bar. Once
 * the pushed month is no longer the current one it shows the budget total
 * and "Open Stax to update" instead of last month's spend and categories.
 */
class ThisMonthWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_this_month
    override val fallbackBox = WidgetSizing.Box(280f, 130f)

    private class Slot(val row: Int, val dot: Int, val name: Int, val pct: Int)

    private val slots = listOf(
        Slot(R.id.mini_cat_1, R.id.mini_cat_1_dot, R.id.mini_cat_1_name, R.id.mini_cat_1_pct),
        Slot(R.id.mini_cat_2, R.id.mini_cat_2_dot, R.id.mini_cat_2_name, R.id.mini_cat_2_pct),
        Slot(R.id.mini_cat_3, R.id.mini_cat_3_dot, R.id.mini_cat_3_name, R.id.mini_cat_3_pct),
    )

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        val data = env.data
        // Root opens Home; the pill carries stax://add, which AppShell routes
        // to Add (see lib/state/widget_launch.dart). A different data URI
        // keeps the two PendingIntents distinct.
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )
        setOnClickPendingIntent(
            R.id.quick_add,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java, Uri.parse("stax://add")),
        )

        val fresh = env.month.fresh
        val over = fresh && data.getBoolean("over_budget", false)
        val budget = env.budgetTotal
        val showSpent = fresh || budget != null
        val heroLabel = ctx.getString(if (fresh) R.string.widget_this_month_spent_label else R.string.widget_budget_word)
        val hero = if (fresh) env.string("spent_this_month_text", "") else budget.orEmpty()
        val left = if (fresh) env.string("left_text", "") else ctx.getString(R.string.widget_stale_update)
        val plan = WidgetSizing.month(env.metrics.box, env.metrics.ratio, hero, heroLabel, env.em)

        setPaddingDp(ctx, R.id.widget_root, plan.pad)
        setTextViewText(R.id.month_label, env.month.label)
        setTextDp(R.id.month_label, plan.label)
        setTextDp(R.id.quick_add_pill, plan.pillText)
        setPaddingDp(ctx, R.id.quick_add_pill, plan.pillPadH, plan.pillPadV, plan.pillPadH, plan.pillPadV)

        show(R.id.spent_row, showSpent)
        setTextViewText(R.id.spent_label, heroLabel)
        setTextDp(R.id.spent_label, plan.caption)
        setTextViewText(R.id.spent_value, hero)
        setTextDp(R.id.spent_value, plan.hero)

        setTextViewText(R.id.left_text, left)
        setTextDp(R.id.left_text, plan.caption)
        setInt(R.id.left_text, "setTextColor", ctx.overBudgetColor(over))
        show(R.id.spent_vs_budget, fresh)
        setTextViewText(R.id.spent_vs_budget, env.string("spent_vs_budget_text", ""))
        setTextDp(R.id.spent_vs_budget, plan.caption * 0.92f)
        setInt(
            R.id.spent_vs_budget,
            "setTextColor",
            ctx.getColor(if (over) R.color.stax_crit else R.color.stax_ink3),
        )

        bindBudgetBar(
            fresh,
            if (fresh) data.getInt("budget_progress_pct", 0) else 0,
            over,
            R.id.progress_bar,
            R.id.progress_bar_over,
            R.id.over_icon,
        )
        setHeightDp(R.id.progress_bar, plan.bar)
        setHeightDp(R.id.progress_bar_over, plan.bar)

        val count = if (fresh) data.getInt("category_count", 0) else 0
        val rows = minOf(count, plan.catRows)
        show(R.id.mini_cats, rows > 0)
        slots.forEachIndexed { index, slot ->
            bindCategorySlot(data, index + 1, slot, visible = index < rows, textDp = plan.catText)
        }
    }

    /**
     * Shows/hides and binds one of the three category rows: visible only
     * while it is within how many categories had spend this month and how
     * many rows the widget's height can hold.
     */
    private fun RemoteViews.bindCategorySlot(
        data: SharedPreferences,
        number: Int,
        slot: Slot,
        visible: Boolean,
        textDp: Float,
    ) {
        show(slot.row, visible)
        if (!visible) return
        setTextViewText(slot.name, data.getString("category_${number}_name", ""))
        setTextDp(slot.name, textDp)
        setTextViewText(slot.pct, data.getString("category_${number}_pct_text", ""))
        setTextDp(slot.pct, textDp)

        val colorHex = data.getString("category_${number}_color", null)
        if (colorHex != null) {
            try {
                setInt(slot.dot, "setColorFilter", Color.parseColor(colorHex))
            } catch (_: IllegalArgumentException) {
                // Malformed hex from the DB - leave the dot at its default
                // tint rather than crashing the widget's bind.
            }
        }
    }
}
