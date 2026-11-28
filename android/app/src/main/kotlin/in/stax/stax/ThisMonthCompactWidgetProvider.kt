package `in`.stax.stax

import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "This Month", compact (2x2): month label, spent amount, a spent-vs-budget
 * bar and one "pct · left" line - the square compaction of
 * [ThisMonthWidgetProvider] for when there isn't room for its category chips
 * or quick-add pill.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service_io.dart) - this class only ever displays
 * them, it never formats currency or does budget math itself. Once the pushed
 * month is no longer the current one it shows [WidgetEnv.budgetTotal] and
 * "Open Stax to update" instead of last month's spend.
 */
class ThisMonthCompactWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_this_month_compact
    override val fallbackBox = WidgetSizing.Box(150f, 150f)

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )

        val fresh = env.month.fresh
        val over = fresh && env.data.getBoolean("over_budget", false)
        val hero = if (fresh) env.string("spent_this_month_text", "") else env.staleHero()
        val percent = if (fresh) env.string("budget_percent_text", "") else env.staleCaption()
        val left = if (fresh) env.string("left_compact_text", "") else ""
        val separator = ctx.getString(R.string.widget_dot_separator)
        val plan = WidgetSizing.stack(
            env.metrics.box,
            env.metrics.ratio,
            hero,
            if (fresh) percent + separator + left else percent,
            WidgetSizing.HERO_FRAC_THIS_MONTH_COMPACT,
            env.em,
        )

        setPaddingDp(ctx, R.id.widget_root, plan.pad)
        setTextViewText(R.id.month_label, env.headerLabel())
        setTextDp(R.id.month_label, plan.label)
        setTextViewText(R.id.spent_value, hero)
        setTextDp(R.id.spent_value, plan.hero)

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

        setTextViewText(R.id.budget_percent, percent)
        setTextDp(R.id.budget_percent, plan.caption)
        setInt(R.id.budget_percent, "setMaxLines", if (fresh) 1 else 2)
        show(R.id.caption_dot, fresh)
        show(R.id.left_compact, fresh)
        setTextDp(R.id.caption_dot, plan.caption)
        setTextViewText(R.id.left_compact, left)
        setTextDp(R.id.left_compact, plan.caption)
        setInt(R.id.left_compact, "setTextColor", ctx.overBudgetColor(over))
    }
}
