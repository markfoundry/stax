package `in`.stax.stax

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Pure sizing math for the home-screen widgets (no Android imports, so
 * WidgetSizingTest runs on the JVM).
 *
 * One UI lays a widget out at the size AppWidgetManager reports, then scales
 * the whole thing by `hsResizeRatio` (about 0.83 on a Galaxy S24). Two rules
 * follow, and every plan below applies them:
 * - sizes that are a fraction of the reported box need no correction, the
 *   ratio cancels out;
 * - absolute floors ("captions at least 11dp on screen") are divided by the
 *   ratio to get the layout dp that produce them ([Metrics.abs]).
 *
 * Text is always set in dp, never sp, so the system font scale can neither
 * shrink it nor make it overflow. All results are layout dp.
 *
 * The constants named *Gap / *Margin mirror the fixed margins in
 * res/layout/widget_*.xml; change them together.
 */
object WidgetSizing {
    /** Measured text widths are padded by this much to absorb font differences. */
    const val SLACK = 1.1f

    /** Hero number as a fraction of the shorter side, per widget (the brief asks for roughly 18-22%). */
    const val HERO_FRAC_THIS_MONTH_COMPACT = 0.22f
    const val HERO_FRAC_BUDGET_SQUARE = 0.22f

    private const val MIN_RATIO = 0.5f
    private const val MAX_RATIO = 1.2f

    /** Width of [text] in ems (1.0 = as wide as its font size). */
    fun interface Em {
        fun of(text: String): Float
    }

    /** One UI's `hsResizeRatio`, or 1 when it is absent or out of range. */
    fun resizeRatio(raw: Float?): Float =
        if (raw != null && raw in MIN_RATIO..MAX_RATIO) raw else 1f

    data class Box(val w: Float, val h: Float)

    class Metrics(val box: Box, val ratio: Float) {
        val w get() = box.w
        val h get() = box.h
        val short get() = min(box.w, box.h)

        /** Layout dp that appear as [onScreenDp] once the launcher scales the widget. */
        fun abs(onScreenDp: Float) = onScreenDp / ratio
    }

    fun clamp(v: Float, lo: Float, hi: Float) = max(lo, min(hi, v))

    /** [want] shrunk until [text] fits [maxWidth], never below [floor]. */
    fun fit(text: String, want: Float, maxWidth: Float, floor: Float, em: Em): Float {
        val width = em.of(text) * SLACK
        if (width <= 0f) return max(want, floor)
        return max(floor, min(want, maxWidth / width))
    }

    /** Text size and spacing for the 2x2 stacks: month label, hero, bar, caption. */
    data class StackPlan(
        val pad: Float,
        val label: Float,
        val hero: Float,
        val caption: Float,
        val bar: Float,
    )

    private const val STACK_BAR_MARGIN = 8f
    private const val STACK_CAPTION_MARGIN = 6f
    private const val LINE = 1.2f

    fun stack(
        box: Box,
        ratio: Float,
        heroText: String,
        captionText: String,
        heroFrac: Float,
        em: Em,
    ): StackPlan {
        val m = Metrics(box, ratio)
        val pad = clamp(0.085f * m.short, m.abs(9f), m.abs(18f))
        val inner = m.w - 2 * pad
        val caption = fit(captionText, clamp(0.075f * m.short, m.abs(12f), m.abs(15f)), inner, m.abs(11f), em)
        val label = clamp(0.075f * m.short, m.abs(11f), m.abs(14f))
        val bar = clamp(0.045f * m.short, m.abs(6f), m.abs(10f))
        var hero = fit(heroText, heroFrac * m.short, inner, m.abs(16f), em)
        val fixed = LINE * label + STACK_BAR_MARGIN + bar + STACK_CAPTION_MARGIN + LINE * caption
        val room = m.h - 2 * pad - fixed
        if (LINE * hero > room) hero = max(m.abs(16f), room / LINE)
        return StackPlan(pad, label, hero, caption, bar)
    }

    /** The 2x1 strip: percent over a caption, or one line when it is too short for two. */
    data class StripPlan(
        val twoLine: Boolean,
        val padV: Float,
        val padH: Float,
        val hero: Float,
        val caption: Float,
        val oneLine: Float,
        /** Whether [captionText] fits one line at [caption]; false means the provider should shorten it. */
        val captionFits: Boolean,
    )

    fun strip(box: Box, ratio: Float, captionText: String, oneLineText: String, em: Em): StripPlan {
        val m = Metrics(box, ratio)
        val padV = clamp(0.1f * m.h, 3f, m.abs(8f))
        val padH = clamp(0.06f * m.w, 8f, m.abs(14f))
        val room = m.h - 2 * padV
        val caption = fit(captionText, clamp(0.22f * room, m.abs(11f), m.abs(14f)), m.w - 2 * padH, m.abs(11f), em)
        var hero = clamp(0.45f * room, m.abs(14f), m.abs(28f))
        if (LINE * hero + 1.25f * caption > room) hero = (room - 1.25f * caption) / LINE
        val twoLine = hero >= m.abs(14f) - 0.01f
        val oneLine = fit(oneLineText, clamp(0.4f * room, m.abs(11f), m.abs(16f)), m.w - 2 * padH, m.abs(11f), em)
        val captionFits = em.of(captionText) * caption * SLACK <= m.w - 2 * padH
        return StripPlan(twoLine, padV, padH, max(hero, 0f), caption, oneLine, captionFits)
    }

    /** The 4x2 "This month" card. [catRows] is how many of the 3 category rows fit. */
    data class MonthPlan(
        val pad: Float,
        val label: Float,
        val hero: Float,
        val caption: Float,
        val pillText: Float,
        val pillPadV: Float,
        val pillPadH: Float,
        val catText: Float,
        val catRows: Int,
        val bar: Float,
    )

    private const val MONTH_BAR_MARGIN = 8f
    private const val MONTH_CATS_MARGIN = 10f
    private const val MONTH_CAT_GAP = 4f
    private const val PILL_HIT_PAD = 4f

    fun month(box: Box, ratio: Float, heroText: String, heroLabel: String, em: Em): MonthPlan {
        val m = Metrics(box, ratio)
        val pad = clamp(0.075f * m.h, m.abs(9f), m.abs(16f))
        val label = clamp(0.085f * m.h, m.abs(11f), m.abs(13f))
        val caption = clamp(0.085f * m.h, m.abs(11f), m.abs(14f))
        val pillText = clamp(0.1f * m.h, m.abs(12f), m.abs(15f))
        val pillPadV = 0.45f * pillText
        val pillPadH = pillText
        val pillHeight = LINE * pillText + 2 * pillPadV
        val header = max(pillHeight + 2 * PILL_HIT_PAD, LINE * label)
        val bar = clamp(0.05f * m.h, m.abs(6f), m.abs(9f))
        val catText = clamp(0.08f * m.h, m.abs(11f), m.abs(13f))

        val inner = m.w - 2 * pad
        val labelWidth = em.of(heroLabel) * caption * SLACK + 6f
        var hero = fit(heroText, clamp(0.18f * m.h, m.abs(20f), m.abs(34f)), inner - labelWidth, m.abs(18f), em)
        val avail = m.h - 2 * pad
        fun used(h: Float) = header + LINE * h + 2f + LINE * caption + MONTH_BAR_MARGIN + bar
        if (used(hero) > avail) hero = max(m.abs(18f), hero - (used(hero) - avail) / LINE)
        val catRow = LINE * catText + MONTH_CAT_GAP
        val left = avail - used(hero) - MONTH_CATS_MARGIN + MONTH_CAT_GAP
        val rows = clamp(floor(left / catRow), 0f, 3f).toInt()
        return MonthPlan(pad, label, hero, caption, pillText, pillPadV, pillPadH, catText, rows, bar)
    }

    /** The two trend widgets: month label, sparkline, amount row. */
    data class TrendPlan(
        val pad: Float,
        val label: Float,
        val hero: Float,
        val caption: Float,
    )

    /**
     * [rowText] is the whole amount-and-delta line for the 4x2; [heroText] the
     * amount alone for the 2x2, which gives it a line of its own.
     */
    fun trend(box: Box, ratio: Float, wide: Boolean, heroText: String, rowText: String, em: Em): TrendPlan {
        val m = Metrics(box, ratio)
        val pad = clamp(if (wide) 0.075f * m.h else 0.085f * m.short, m.abs(9f), m.abs(16f))
        val inner = m.w - 2 * pad
        val label = clamp(0.085f * m.h, m.abs(11f), m.abs(13f))
        if (wide) {
            val caption = fit(rowText, clamp(0.09f * m.h, m.abs(11.5f), m.abs(14f)), inner, m.abs(11f), em)
            return TrendPlan(pad, label, caption, caption)
        }
        val caption = clamp(0.075f * m.short, m.abs(12f), m.abs(14f))
        val hero = fit(heroText, 0.17f * m.short, inner, m.abs(14f), em)
        return TrendPlan(pad, clamp(0.075f * m.short, m.abs(11f), m.abs(14f)), hero, caption)
    }

    /** The 4x1 quick-add strip: two pills, then as many category chips as fit. */
    data class QuickAddPlan(
        val pad: Float,
        val pillText: Float,
        val pillPadV: Float,
        val pillPadH: Float,
        val chipText: Float,
        val chipPadV: Float,
        val chips: Int,
        val showPlus: Boolean,
    )

    const val QUICK_GAP = 6f
    private const val CHIP_MIN_WIDTH = 50f
    private const val CHIP_CHROME = 33f
    private const val PILL_HEIGHT_FRAC = 0.62f
    private const val PILL_MIN_PAD = 4f

    fun quickAdd(box: Box, ratio: Float, names: List<String>, em: Em): QuickAddPlan {
        val m = Metrics(box, ratio)
        val pad = clamp(0.09f * m.h, 3f, m.abs(8f))
        val room = m.h - 2 * pad
        val inner = m.w - 2 * pad
        var pillText = clamp(0.27f * room, m.abs(11f), m.abs(14f))
        fun labelsWidth(text: Float, plus: Boolean): Float {
            val expense = if (plus) "+ Expense" else "Expense"
            val income = if (plus) "+ Income" else "Income"
            return (em.of(expense) + em.of(income)) * text * SLACK
        }
        fun fitsTight(text: Float, plus: Boolean) =
            labelsWidth(text, plus) + 4 * PILL_MIN_PAD + QUICK_GAP <= inner
        var showPlus = true
        if (!fitsTight(pillText, true)) {
            val room2 = inner - 4 * PILL_MIN_PAD - QUICK_GAP
            pillText = max(m.abs(11f), pillText * room2 / labelsWidth(pillText, true))
            if (!fitsTight(pillText, true)) showPlus = false
        }
        val chipText = clamp(0.26f * room, m.abs(11f), m.abs(13f))
        val roomy = labelsWidth(pillText, showPlus) + 4 * 0.8f * pillText + QUICK_GAP
        val left = inner - roomy
        val chips = chipsThatFit(names, left, chipText, m, em)
        val padH = if (chips > 0) 0.8f * pillText
        else clamp((inner - QUICK_GAP - labelsWidth(pillText, showPlus)) / 4, PILL_MIN_PAD, 0.8f * pillText)
        // Tall cells get tall pills: padding grows, so no width is spent on it.
        val pillPadV = max(0.5f * pillText, (PILL_HEIGHT_FRAC * room - LINE * pillText) / 2)
        return QuickAddPlan(
            pad = pad,
            pillText = pillText,
            pillPadV = pillPadV,
            pillPadH = padH,
            chipText = chipText,
            chipPadV = max(0f, (LINE * pillText + 2 * pillPadV - LINE * chipText) / 2),
            chips = chips,
            showPlus = showPlus,
        )
    }

    /**
     * How many of [names] to show in [left] dp: the most whose full names fit
     * their share, or a single (ellipsized) chip when only that much room is left.
     */
    private fun chipsThatFit(names: List<String>, left: Float, chipText: Float, m: Metrics, em: Em): Int {
        if (names.isEmpty() || left < m.abs(CHIP_MIN_WIDTH) + QUICK_GAP) return 0
        for (k in names.size downTo 1) {
            val share = (left - k * QUICK_GAP) / k
            val fits = names.take(k).all { CHIP_CHROME + em.of(it) * chipText * SLACK <= share }
            if (fits) return k
        }
        return 1
    }
}

/** Calendar-month stamp the app pushes with the data, and the checks on it. */
object WidgetMonth {
    private val NAMES = arrayOf(
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    )

    /** "2026-11": what Dart's `widget_month` holds. [month] is 1-12. */
    fun stamp(year: Int, month: Int) = "%04d-%02d".format(java.util.Locale.US, year, month)

    /** English month name, matching Dart's `monthFullName`. [month] is 1-12. */
    fun label(month: Int) = NAMES[(month - 1).coerceIn(0, 11)]

    /** True only when the pushed data belongs to the calendar month [year]-[month]. */
    fun isCurrent(stored: String?, year: Int, month: Int) = stored == stamp(year, month)
}
