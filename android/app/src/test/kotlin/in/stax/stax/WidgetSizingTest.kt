package `in`.stax.stax

import `in`.stax.stax.WidgetSizing.Box
import `in`.stax.stax.WidgetSizing.Em
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetSizingTest {
    // Bold sans: digits and letters 0.6em, separators narrower.
    private val em = Em { text -> text.sumOf { c -> if (c in ",. :%·↑↓") 0.3 else 0.6 }.toFloat() }

    private val samsung = 0.8333f

    @Test
    fun ratioFallsBackToOne() {
        assertEquals(1f, WidgetSizing.resizeRatio(null), 0f)
        assertEquals(1f, WidgetSizing.resizeRatio(0f), 0f)
        assertEquals(1f, WidgetSizing.resizeRatio(7f), 0f)
        assertEquals(samsung, WidgetSizing.resizeRatio(samsung), 0f)
    }

    @Test
    fun ownersTwoByTwoFillsTheCard() {
        // Reported 201x227 on a Galaxy S24, shown at 0.8333 of that.
        val plan = WidgetSizing.stack(
            Box(201f, 227f),
            samsung,
            "₹0",
            "0% · ₹21k left",
            WidgetSizing.HERO_FRAC_THIS_MONTH_COMPACT,
            em,
        )
        // Shown at 167x189: the hero is 18-22% of the shorter on-screen side.
        val heroOnScreen = plan.hero * samsung
        assertTrue("hero $heroOnScreen", heroOnScreen in (0.18f * 167f)..(0.22f * 167f + 0.5f))
        assertTrue(plan.caption * samsung >= 11.9f)
        assertTrue(plan.label * samsung >= 11f)
    }

    @Test
    fun proportionalSizesIgnoreTheRatio() {
        val a = WidgetSizing.stack(Box(200f, 200f), 1f, "₹0", "0%", 0.20f, em)
        val b = WidgetSizing.stack(Box(200f, 200f), samsung, "₹0", "0%", 0.20f, em)
        assertEquals(a.hero, b.hero, 0.01f)
    }

    @Test
    fun longAmountShrinksToTheCardWidth() {
        val text = "₹12,34,567"
        val plan = WidgetSizing.stack(Box(150f, 150f), 1f, text, "41% · ₹21k left", 0.20f, em)
        assertTrue(em.of(text) * plan.hero * WidgetSizing.SLACK <= 150f - 2 * plan.pad + 0.01f)
        assertTrue(plan.hero >= 16f)
    }

    @Test
    fun stackContentFitsTheMinimumSize() {
        for (ratio in listOf(1f, samsung)) {
            val box = Box(110f, 110f)
            val p = WidgetSizing.stack(box, ratio, "₹1,21,500", "100% · ₹21k over", WidgetSizing.HERO_FRAC_THIS_MONTH_COMPACT, em)
            val need = 1.2f * p.label + 1.2f * p.hero + 8f + p.bar + 6f + 1.2f * p.caption
            assertTrue("need $need of ${box.h - 2 * p.pad}", need <= box.h - 2 * p.pad + 0.5f)
            assertTrue(p.caption * ratio >= 10.99f)
        }
    }

    @Test
    fun stripGoesToOneLineWhenTooShort() {
        assertTrue(WidgetSizing.strip(Box(160f, 58f), 1f, "₹8.6k left", "41% · ₹8.6k left", em).twoLine)
        val tight = WidgetSizing.strip(Box(160f, 30f), 1f, "₹8.6k left", "41% · ₹8.6k left", em)
        assertFalse(tight.twoLine)
        assertTrue(tight.oneLine >= 11f)
    }

    @Test
    fun stripCaptionStaysReadable() {
        val p = WidgetSizing.strip(Box(110f, 40f), 1f, "₹8.6k left", "41% · ₹8.6k left", em)
        assertTrue(p.caption >= 11f)
        assertTrue(1.2f * p.hero + 1.25f * p.caption <= 40f - 2 * p.padV + 0.5f)
    }

    @Test
    fun monthCardDropsCategoryRowsToFit() {
        assertEquals(0, WidgetSizing.month(Box(250f, 110f), 1f, "₹21,430", "Spent", em).catRows)
        assertEquals(3, WidgetSizing.month(Box(330f, 220f), 1f, "₹21,430", "Spent", em).catRows)
        val mid = WidgetSizing.month(Box(300f, 160f), 1f, "₹21,430", "Spent", em).catRows
        assertTrue("rows $mid", mid in 1..2)
    }

    @Test
    fun monthCardHeroFitsItsRow() {
        val p = WidgetSizing.month(Box(250f, 110f), 1f, "₹12,34,567", "Spent", em)
        val room = 250f - 2 * p.pad - (em.of("Spent") * p.caption * WidgetSizing.SLACK + 6f)
        assertTrue(em.of("₹12,34,567") * p.hero * WidgetSizing.SLACK <= room + 0.5f)
        assertTrue(p.caption >= 11f)
    }

    private val names = listOf("Food", "Transport", "Shopping")

    @Test
    fun quickAddKeepsPillsAndFitsChipsByWidth() {
        val wide = WidgetSizing.quickAdd(Box(600f, 58f), 1f, names, em)
        assertEquals(3, wide.chips)
        assertTrue(wide.showPlus)
        val typical = WidgetSizing.quickAdd(Box(330f, 58f), 1f, names, em)
        assertTrue("chips ${typical.chips}", typical.chips in 1..2)
        assertEquals(1, WidgetSizing.quickAdd(Box(480f, 58f), 1f, names.take(1), em).chips)
        assertEquals(0, WidgetSizing.quickAdd(Box(480f, 58f), 1f, emptyList(), em).chips)
    }

    @Test
    fun quickAddShowsFewerChipsRatherThanCutNamesShort() {
        val long = listOf("Food & Dining", "Entertainment", "Transportation")
        val p = WidgetSizing.quickAdd(Box(400f, 58f), 1f, long, em)
        assertTrue("chips ${p.chips}", p.chips in 1..2)
    }

    @Test
    fun quickAddPillsFillTheirCell() {
        // Roughly a Galaxy S24 4x1: reported 400x105, shown at 0.8333.
        val box = Box(400f, 105f)
        val p = WidgetSizing.quickAdd(box, samsung, names, em)
        val room = box.h - 2 * p.pad
        val pillHeight = 1.2f * p.pillText + 2 * p.pillPadV
        assertTrue("pill $pillHeight of $room", pillHeight >= 0.55f * room)
        // At the guaranteed minimum height nothing grows.
        val min = WidgetSizing.quickAdd(Box(250f, 40f), 1f, names, em)
        val minRoom = 40f - 2 * min.pad
        assertTrue(1.2f * min.pillText + 2 * min.pillPadV <= minRoom + 0.5f)
    }

    @Test
    fun quickAddPillsFitTheNarrowestStrip() {
        val box = Box(130f, 40f)
        val p = WidgetSizing.quickAdd(box, 1f, names, em)
        assertEquals(0, p.chips)
        assertTrue(p.pillText >= 11f)
        val labels = (em.of("Expense") + em.of("Income")) * p.pillText * WidgetSizing.SLACK
        val inner = box.w - 2 * p.pad
        assertTrue("need ${labels + 4 * p.pillPadH} of $inner", labels + 4 * p.pillPadH + WidgetSizing.QUICK_GAP <= inner + 0.5f)
    }

    @Test
    fun stripCaptionFitFlagsAnOverlongStaleCaption() {
        val tight = WidgetSizing.strip(Box(110f, 40f), 1f, "Open Stax to update", "Open Stax to update", em)
        assertFalse(tight.captionFits)
        val roomy = WidgetSizing.strip(Box(201f, 105f), samsung, "Open Stax to update", "Open Stax to update", em)
        assertTrue(roomy.captionFits)
        assertTrue(WidgetSizing.strip(Box(110f, 40f), 1f, "to update", "Open Stax to update", em).captionFits)
    }

    @Test
    fun trendCompactGivesTheAmountItsOwnLine() {
        val p = WidgetSizing.trend(Box(160f, 160f), 1f, wide = false, heroText = "₹21,430", rowText = "", em = em)
        assertTrue(p.hero >= 14f && p.caption >= 11f)
    }

    @Test
    fun monthStampIsCalendarMonth() {
        assertEquals("2026-11", WidgetMonth.stamp(2026, 11))
        assertEquals("2026-01", WidgetMonth.stamp(2026, 1))
        assertTrue(WidgetMonth.isCurrent("2026-11", 2026, 11))
        assertFalse(WidgetMonth.isCurrent("2026-10", 2026, 11))
        assertFalse(WidgetMonth.isCurrent("2025-11", 2026, 11))
        assertFalse(WidgetMonth.isCurrent(null, 2026, 11))
        assertEquals("December", WidgetMonth.label(12))
        assertEquals("January", WidgetMonth.label(1))
    }
}
