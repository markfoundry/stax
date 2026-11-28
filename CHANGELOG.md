# Changelog

## Unreleased

Logic fixes from a month-rollover and money audit. No schema change.

### Fixed
- Recurring entries: two triggers landing together (open, resume, midnight) no longer post the
  same occurrence twice. Switching a paused rule back on skips the paused months instead of
  back-posting them. Editing a rule on a short month no longer drops its "31st" anchor.
- Budgets: removing a budget that carried forward from an earlier month ends it from that month
  on and leaves past months alone. One overall budget per month, even on two quick saves.
- Notifications: budget alerts and bill reminders no longer share ids above 10000. Reminders
  scheduled under the old ids are cleared once. Turning bill reminders off, or changing the lead
  time, applies at once. A reminder for a date-only bill goes out at 9 AM, not midnight.
- Home pace line ("N days left") moves at midnight, and the Insights calendar follows the month
  after a rollover. Home-screen widgets get a fresh push on every resume and midnight tick.
- SMS capture: an available balance that comes before the amount is never the amount;
  "transferred to your a/c" is a credit; autopay debits, loan EMIs and cash deposit/withdrawal
  alerts are read; a do-not-share-OTP footer no longer hides a real alert; the same payment
  reported twice is flagged in To review; a trusted merchant's refund is held instead of
  auto-filed under an expense category.

## 1.2.0+3 - 2026-11-11

Opt-in SMS auto-capture. Schema v5 (migrates from v4 on first open).

### Added
- Settings > Auto-capture: off by default, a plain disclosure before the SMS permission prompt
  (including what Android's own prompt says), and a status line (On, N waiting / Off / SMS
  permission is off). Without the permission it shows the restricted-settings hint and an Open
  app settings button, and the import is locked.
- To review inbox (card on Home and Activity): amount with sign and the word Credit or Debit,
  merchant, account last-4, suggested category, possible-duplicate and card-bill/transfer skip
  states. Add, Edit, Skip, Not a transaction, Dismiss, and Auto-add from now on per merchant.
- Tapping the capture notification ("New bank messages to check") opens To review, also after
  Android killed Stax in the background.
- Auto-adds from the last week list under Added automatically in To review, each with Undo.
- Import last 90 days (Settings > Auto-capture, only while capture is on): asks to read SMS at
  that moment, reads only alphanumeric sender IDs, and puts every match in To review (never
  auto-added). Re-running skips anything already captured; shows "N to review, M skipped as
  duplicates".
- Merchant rules (Settings > Auto-capture): every learned merchant with its category or Always
  skipped; turn auto-add off or forget a merchant.

### Privacy
- Only alphanumeric bank sender IDs are read. Raw SMS text is held on the phone only until Stax
  next opens and reads out the amount, then deleted (turning capture off deletes it too); it is
  never in a backup or CSV export. No internet permission.
- A trusted merchant auto-adds only from the sender it was trusted on (with an operator prefix
  like AX-) and below 10x its largest confirmed amount; anything else waits in To review with the
  reason.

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
- Home-screen widgets use the new text and state colors. On This Month (4x2) a "+ Add" pill (48dp
  target) opens Add directly, the top-3 legend shows full names one per row, and over budget shows
  the true percent ("113% used"), "X over" and a red bar with an alert icon.
- Neutral categories (Other, Entertainment) fold into one "Everything else" slab on the Stack and
  one gray arc on the donut. Past-month trend bars meet 3:1 on the card.
- Without a budget, Home shows no ring; "Set budget" is a tonal pill under the hero.
- Labels on Insights, Add and Settings are sentence case instead of ALL-CAPS.
- The saved theme paints on the first frame (no dark flash for light-theme users).

### Fixed
- Progress bar fills on Insights and Budgets never painted.
- Recent cards on Home clipped the time line, and overflowed at 1.3x text.
- The empty amount on Add showed a tiny "0" under a hero-height cursor.
- A widget tap with the app open stacked a second app shell (Flutter deep linking is now off).
- Days left on Home could divide by zero on a month whose last day is a 23h DST day.
- Settings showed v1.0.0.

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
