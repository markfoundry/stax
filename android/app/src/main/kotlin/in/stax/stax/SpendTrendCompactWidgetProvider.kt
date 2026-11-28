package `in`.stax.stax

import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "Spend trend", compact (2x2): the same daily-spend sparkline as
 * [SpendTrendWidgetProvider], with the amount on a line of its own and the
 * delta under it, without the "vs last month" suffix. See that class's doc
 * comment for how the sparkline bitmap gets here; [bindBitmapOrHide] is the
 * shared decode step.
 */
class SpendTrendCompactWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_spend_trend_compact
    override val fallbackBox = WidgetSizing.Box(150f, 150f)

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )

        val fresh = env.month.fresh
        val amount = if (fresh) env.string("trend_amount_short_text", "") else ctx.getString(R.string.widget_stale_open)
        val delta = if (fresh) env.string("trend_delta_text", "") else ctx.getString(R.string.widget_stale_to_update)
        val plan = WidgetSizing.trend(env.metrics.box, env.metrics.ratio, false, amount, "", env.em)

        setPaddingDp(ctx, R.id.widget_root, plan.pad)
        setTextViewText(R.id.month_label, env.month.label)
        setTextDp(R.id.month_label, plan.label)
        bindBitmapOrHide(R.id.spark_image, if (fresh) env.data.getString("trend_spark_2x2", null) else null)

        setTextViewText(R.id.trend_amount, amount)
        setTextDp(R.id.trend_amount, plan.hero)
        setTextViewText(R.id.trend_delta, delta)
        setTextDp(R.id.trend_delta, plan.caption)
        setInt(
            R.id.trend_delta,
            "setTextColor",
            if (fresh) ctx.trendDirectionColor(env.data.getString("trend_direction", "flat")) else ctx.getColor(R.color.stax_ink2),
        )
    }
}
