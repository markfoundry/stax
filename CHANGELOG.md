# Changelog

## 1.1.0+2 - 2026-11-07 ("Coin Edge")

Visual, motion and honesty pass. No schema change; existing data is fully compatible.

### Added
- Home hero answers one question: "Left to spend". The budget ring gains a pace tick and one pace
  sentence with a state icon; Spent and Income share one row (8 numbers down to 3).
- The Stack on Home: one column of rounded category slabs (top 6 plus "Everything else") with a
  dashed budget ceiling and a 48dp legend row per slab.
- The Settle: after saving a new expense, Home rolls Left to spend and the totals from the old value
  to the new one, sweeps the ring, grows the saved category's slab, and tints copper or red when
  80% or 100% of the budget is crossed.
- Motion tokens and a haptics wrapper (success on save, selection on tab change, warning on a
  budget threshold). Every animation respects the system reduced-motion setting.

### Changed
- New state colors: verdigris (safe), copper (caution), red (over budget only). Lime is now used
  only for actions; budget data stays indigo. Every state is an icon plus words, never color alone.
- Category palette remapped for contrast and color-blind separation; Bills moved off violet;
  Entertainment and Other are neutral.
- Text roles ink2, ink3, good, warn and crit meet 4.5:1 on cards in both themes.
- Nav labels: Home, Activity, Insights, Budgets.
- The category donut moved to Insights, restyled with gaps and a one-time sweep. The current
  month's trend bar is indigo instead of lime.
- Budgets rings use the new tokens; over budget reads "X over" in red with an icon.
- Home-screen widgets use the new text and state colors. On This Month (4x2) the "+" pill opens
  Add directly and the category dots use the app palette.
- Labels on Insights, Add and Settings are sentence case instead of ALL-CAPS.
- The saved theme paints on the first frame (no dark flash for light-theme users).

### Fixed
- Progress bar fills on Insights and Budgets never painted.

### Removed
- The Month start setting (it was not wired to anything).
- Safe per day, Days left and duplicate figures on the Home hero.

### Known gaps
- The 2x2 budget ring widget is not in this release. This Month (4x2) was checked on an emulator
  launcher; the other widget sizes were recolored but not re-checked on a launcher.
- 60fps on the Home Settle in profile mode is unverified on a real device.
- Reduced motion is verified in widget tests only; Android animator scale 0 and web
  prefers-reduced-motion still need a device check.
- The Stack fills with the month's spend; the dashed budget ceiling appears only from 80% of the
  budget, and other slabs shrink slightly while the saved slab grows.
- Budgets and Insights entrance sweeps play at app launch, not on the first visit to the tab.
- The Settle hand-off between the shell and Add is verified on device, not by a widget test.
