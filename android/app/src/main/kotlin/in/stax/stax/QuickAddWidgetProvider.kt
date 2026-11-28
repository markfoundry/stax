package `in`.stax.stax

import android.app.PendingIntent
import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * "Quick add" (4x1, down to 2x1): a lime "+ Expense" pill, a "+ Income" pill
 * and up to three chips for the most-used expense categories of the last 30
 * days. Each target opens Stax straight on the Add screen through the same
 * widget launch route as [ThisMonthWidgetProvider]'s pill (see
 * lib/state/widget_launch.dart and AppShell), with a query naming what to
 * preselect: `stax://add?kind=income`, `stax://add?kind=expense&category=12`.
 * A cell cannot host an amount field, so the saving is the one tap that
 * lands on Add with the kind and category already set.
 *
 * The chips (`qa_cat_N_id` / `_name` / `_color`) are pushed by
 * HomeWidgetService; a blank name hides its slot, and so does a width too
 * narrow for it. Nothing here depends on the month.
 */
class QuickAddWidgetProvider : StaxWidgetProvider() {
    override val layoutId = R.layout.widget_quick_add
    override val fallbackBox = WidgetSizing.Box(280f, 58f)
    override val dependsOnMonth = false

    private class Chip(val root: Int, val dot: Int, val name: Int)

    private val chips = listOf(
        Chip(R.id.chip_1, R.id.chip_1_dot, R.id.chip_1_name),
        Chip(R.id.chip_2, R.id.chip_2_dot, R.id.chip_2_name),
        Chip(R.id.chip_3, R.id.chip_3_dot, R.id.chip_3_name),
    )

    override fun RemoteViews.bind(env: WidgetEnv) {
        val ctx = env.context
        val data = env.data
        setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(ctx, MainActivity::class.java),
        )
        setOnClickPendingIntent(R.id.quick_expense, addIntent(ctx, "expense"))
        setOnClickPendingIntent(R.id.quick_income, addIntent(ctx, "income"))

        val names = chips.indices.map { data.getString("qa_cat_${it + 1}_name", "").orEmpty() }
        val shown = names.takeWhile { it.isNotBlank() }.take(data.getInt("qa_count", 0).coerceAtLeast(0))
        val plan = WidgetSizing.quickAdd(env.metrics.box, env.metrics.ratio, shown, env.em)

        setPaddingDp(ctx, R.id.widget_root, plan.pad)
        setTextViewText(
            R.id.quick_expense,
            ctx.getString(if (plan.showPlus) R.string.widget_quick_add_expense else R.string.widget_quick_add_expense_plain),
        )
        setTextViewText(
            R.id.quick_income,
            ctx.getString(if (plan.showPlus) R.string.widget_quick_add_income else R.string.widget_quick_add_income_plain),
        )
        for (id in intArrayOf(R.id.quick_expense, R.id.quick_income)) {
            setTextDp(id, plan.pillText)
            setPaddingDp(ctx, id, plan.pillPadH, plan.pillPadV, plan.pillPadH, plan.pillPadV)
        }

        chips.forEachIndexed { index, chip ->
            val visible = index < plan.chips
            show(chip.root, visible)
            if (!visible) return@forEachIndexed
            val number = index + 1
            setTextViewText(chip.name, names[index])
            setTextDp(chip.name, plan.chipText)
            setPaddingDp(ctx, chip.root, 10f, plan.chipPadV, 10f, plan.chipPadV)
            setOnClickPendingIntent(
                chip.root,
                addIntent(ctx, "expense", data.getInt("qa_cat_${number}_id", -1).takeIf { it > 0 }),
            )
            try {
                setInt(chip.dot, "setColorFilter", Color.parseColor(data.getString("qa_cat_${number}_color", null)))
            } catch (_: IllegalArgumentException) {
                // Malformed or missing hex: keep the dot's default tint.
            }
        }
    }

    private fun addIntent(context: Context, kind: String, categoryId: Int? = null): PendingIntent {
        val query = "kind=$kind" + (categoryId?.let { "&category=$it" } ?: "")
        return HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
            Uri.parse("stax://add?$query"),
        )
    }
}
