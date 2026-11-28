package `in`.stax.stax

import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "Budget", 2x2 variant: the same overall-budget percent/left readout as
 * [BudgetCompactWidgetProvider], plus a month label and a progress bar now
 * that there's a square's worth of room.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service_io.dart) - this class only ever displays
 * them, it never formats currency or does budget math itself. A stale month
 * shows the budget total and "Open Stax to update" instead of a percent.
 */
class BudgetCompactSquareWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_budget_compact_square
    override val fallbackBox = WidgetSizing.Box(150f, 150f)

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )

        val fresh = env.month.fresh
        val over = fresh && env.data.getBoolean("over_budget", false)
        val hero = if (fresh) env.string("budget_percent_text", "") else env.staleHero()
        val caption = if (fresh) env.string("left_compact_text", "") else env.staleCaption()
        val plan = WidgetSizing.stack(
            env.metrics.box,
            env.metrics.ratio,
            hero,
            caption,
            WidgetSizing.HERO_FRAC_BUDGET_SQUARE,
            env.em,
        )

        setPaddingDp(ctx, R.id.widget_root, plan.pad)
        setTextViewText(R.id.month_label, env.headerLabel())
        setTextDp(R.id.month_label, plan.label)
        setTextViewText(R.id.budget_percent, hero)
        setTextDp(R.id.budget_percent, plan.hero)

        bindBudgetBar(
            fresh,
            if (fresh) env.data.getInt("budget_progress_pct", 0) else 0,
            over,
            R.id.progress_bar,
            R.id.progress_bar_over,
            R.id.over_icon,
        )
        setHeightDp(R.id.progress_bar, plan.bar)
        setHeightDp(R.id.progress_bar_over, plan.bar)

        setTextViewText(R.id.left_compact, caption)
        setTextDp(R.id.left_compact, plan.caption)
        setInt(R.id.left_compact, "setMaxLines", if (fresh) 1 else 2)
        setInt(R.id.left_compact, "setTextColor", ctx.overBudgetColor(over))
    }
}
