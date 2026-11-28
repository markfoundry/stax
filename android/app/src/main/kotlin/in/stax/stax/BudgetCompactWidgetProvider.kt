package `in`.stax.stax

import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "Budget" (2x1): how much of the overall monthly budget is used and how
 * much is left, as plain text - no ring, no bitmap. Always the overall
 * (categoryId == null) budget, the same one [ThisMonthWidgetProvider]'s bar
 * is scoped to, never a per-category budget.
 *
 * Two lines (percent over what is left) while the strip is tall enough for
 * both at a readable size, otherwise one "pct · left" line. It has no bar,
 * so over budget shows as the crit-coloured text alone.
 *
 * All values are pre-formatted strings written by HomeWidgetService (see
 * lib/services/home_widget_service_io.dart) - this class only ever displays
 * them, it never formats currency or does budget math itself.
 */
class BudgetCompactWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_budget_compact
    override val fallbackBox = WidgetSizing.Box(160f, 58f)

    private fun plan(env: WidgetEnv, hero: String, caption: String): WidgetSizing.StripPlan {
        val oneLine = if (env.month.fresh) {
            hero + env.context.getString(R.string.widget_dot_separator) + caption
        } else {
            env.context.getString(R.string.widget_stale_update)
        }
        return WidgetSizing.strip(env.metrics.box, env.metrics.ratio, caption, oneLine, env.em)
    }

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )

        val fresh = env.month.fresh
        val over = fresh && env.data.getBoolean("over_budget", false)
        var hero = if (fresh) env.string("budget_percent_text", "") else env.staleHero()
        var caption = if (fresh) env.string("left_compact_text", "") else env.staleCaption()
        var plan = plan(env, hero, caption)
        if (!fresh && !plan.captionFits) {
            // Too narrow for "<budget> / Open Stax to update": say just the prompt.
            hero = ctx.getString(R.string.widget_stale_open)
            caption = ctx.getString(R.string.widget_stale_to_update)
            plan = plan(env, hero, caption)
        }
        val oneLine = if (fresh) hero + ctx.getString(R.string.widget_dot_separator) + caption
        else ctx.getString(R.string.widget_stale_update)

        setPaddingDp(ctx, R.id.widget_root, plan.padH, plan.padV, plan.padH, plan.padV)
        show(R.id.two_line, plan.twoLine)
        show(R.id.one_line, !plan.twoLine)
        if (plan.twoLine) {
            setTextViewText(R.id.budget_percent, hero)
            setTextDp(R.id.budget_percent, plan.hero)
            setTextViewText(R.id.left_compact, caption)
            setTextDp(R.id.left_compact, plan.caption)
            setInt(R.id.left_compact, "setTextColor", ctx.overBudgetColor(over))
        } else {
            setTextViewText(R.id.one_line, oneLine)
            setTextDp(R.id.one_line, plan.oneLine)
            setInt(R.id.one_line, "setTextColor", if (over) ctx.getColor(R.color.stax_crit) else ctx.getColor(R.color.stax_ink))
        }
    }
}
