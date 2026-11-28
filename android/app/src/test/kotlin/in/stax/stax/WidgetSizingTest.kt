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
        val plan = WidgetSizing.stack(Box(201f, 227f), samsung, "₹0", "0% · ₹21k left", 0.20f, em)
        val heroOnScreen = plan.hero * samsung
        assertTrue("hero $heroOnScreen", heroOnScreen in 32f..36f)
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
            val p = WidgetSizing.stack(box, ratio, "₹1,21,500", "100% · ₹21k over", 0.20f, em)
            val need = 1.2f * p.label + 1.2f * p.hero + 8f + p.bar + 6f + 1.2f * p.caption
            assertTrue("need $need of ${box.h - 2 * p.pad}", need <= box.h - 2 * p.pad + 0.5f)
            assertTrue(p.caption * ratio >= 10.99f)
        }
    }

    @Test
    fun stripGoesToOneLineWhenTooShort() {
        assertTrue(WidgetSizing.strip(Box(160f, 58f), 1f, "41% · ₹21k left", em).twoLine)
        val tight = WidgetSizing.strip(Box(160f, 30f), 1f, "41% · ₹21k left", em)
        assertFalse(tight.twoLine)
        assertTrue(tight.oneLine >= 11f)
    }

    @Test
    fun stripCaptionStaysReadable() {
        val p = WidgetSizing.strip(Box(110f, 40f), 1f, "41% · ₹21k left", em)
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

    @Test
    fun quickAddKeepsPillsAndFitsChipsByWidth() {
        val wide = WidgetSizing.quickAdd(Box(480f, 58f), 1f, 3, em)
        assertEquals(3, wide.chips)
        assertTrue(wide.showPlus)
        val typical = WidgetSizing.quickAdd(Box(330f, 58f), 1f, 3, em)
        assertTrue("chips ${typical.chips}", typical.chips in 1..2)
        val few = WidgetSizing.quickAdd(Box(480f, 58f), 1f, 1, em)
        assertEquals(1, few.chips)
    }

    @Test
    fun quickAddPillsFitTheNarrowestStrip() {
        val box = Box(130f, 40f)
        val p = WidgetSizing.quickAdd(box, 1f, 3, em)
        assertEquals(0, p.chips)
        assertTrue(p.pillText >= 11f)
        val labels = (em.of("Expense") + em.of("Income")) * p.pillText * WidgetSizing.SLACK
        val inner = box.w - 2 * p.pad
        assertTrue("need ${labels + 4 * p.pillPadH} of $inner", labels + 4 * p.pillPadH + WidgetSizing.QUICK_GAP <= inner + 0.5f)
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
