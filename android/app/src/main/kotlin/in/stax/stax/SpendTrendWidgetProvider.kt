package `in`.stax.stax

import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "Spend trend" (4x2): a sparkline of this month's daily spend so far, plus
 * the month-over-month delta.
 *
 * RemoteViews has no live chart view, so the sparkline is a PNG rendered
 * off-screen by Flutter (see [HomeWidgetSparkline][spark]/home_widget's
 * `renderFlutterWidget`, called from `HomeWidgetService._syncSpendTrend`)
 * and saved to disk; `renderFlutterWidget`'s own `saveFile` step already
 * writes that file's path into this same SharedPreferences bridge under the
 * render key, so `trend_spark_4x2` below is that path, not raw image bytes.
 * [bindBitmapOrHide] (shared with [SpendTrendCompactWidgetProvider]) does
 * the actual decode. A stale month hides the sparkline and the delta, since
 * both describe the previous month.
 *
 * [spark]: lib/services/home_widget_sparkline.dart
 */
class SpendTrendWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_spend_trend
    override val fallbackBox = WidgetSizing.Box(280f, 130f)

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )

        val fresh = env.month.fresh
        val amount = if (fresh) env.string("trend_amount_text", "") else ctx.getString(R.string.widget_stale_update)
        val delta = if (fresh) env.string("trend_delta_text", "") else ""
        val row = if (fresh) {
            amount + ctx.getString(R.string.widget_dot_separator) + delta + ctx.getString(R.string.widget_vs_last_month)
        } else {
            amount
        }
        val plan = WidgetSizing.trend(env.metrics.box, env.metrics.ratio, true, amount, row, env.em)

        setPaddingDp(ctx, R.id.widget_root, plan.pad)
        setTextViewText(R.id.month_label, env.month.label)
        setTextDp(R.id.month_label, plan.label)
        bindBitmapOrHide(R.id.spark_image, if (fresh) env.data.getString("trend_spark_4x2", null) else null)

        setTextViewText(R.id.trend_amount, amount)
        setTextDp(R.id.trend_amount, plan.caption)
        show(R.id.trend_dot, fresh)
        show(R.id.trend_delta, fresh)
        show(R.id.trend_vs, fresh)
        setTextDp(R.id.trend_dot, plan.caption)
        setTextViewText(R.id.trend_delta, delta)
        setTextDp(R.id.trend_delta, plan.caption)
        setTextDp(R.id.trend_vs, plan.caption)
        setInt(
            R.id.trend_delta,
            "setTextColor",
            ctx.trendDirectionColor(env.data.getString("trend_direction", "flat")),
        )
    }
}
