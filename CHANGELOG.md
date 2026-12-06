# Changelog

## Unreleased

## 1.4.0+7 - 2026-12-06

The first Google Play version. No SMS capture in this version, exact amounts everywhere, a much
faster Activity on a long history, and a round of fixes from an independent review. The database
moves to v8 (v7: the budget switch below; v8: an index, no data change). Upgrades from every
earlier version are tested.

### No SMS in this version
- SMS capture is not part of this version and is planned for a later update. The app has no SMS
  permission and no SMS receiver, the Android SMS classes are not in the APK, and the SMS screens
  (Auto-capture, To review, Merchant rules) are not compiled into the app. What stays: the database
  tables for captures, so a backup from an SMS build restores, and the code those tables need.
  One switch (`--dart-define=STAX_SMS_CAPTURE=true`) brings it all back, Dart and Android; the
  tests that open SMS screens need the same define. Rows an earlier build captured stay in the
  database untouched, and merchant rules and card links restored from an SMS-era backup are kept
  (and written into new backups) though this version has no screen for them.

### Fixed in this version
- Money: amounts show their paise. A 199.50 entry read "₹200" on its row and rows did not add up
  to the total above them. Rows, totals, budgets, goals, reports, notifications and widgets are
  exact now (whole amounts still print without ".00"); only the compact k / L / M form rounds.
- Activity on a long history: the list read every transaction and built every row, and each write
  re-read the whole table. It now reads only the month (or date range) on screen from the
  database, through a new index on the date, and builds day cards as they scroll in. With 20,000
  transactions, All time went from about 42 seconds and 20,000 rows built to under a second and
  one screenful. Insights, the trend and budget suggestions no longer load every row either.
- Upgrading from the very first schema (v1) failed with "duplicate column name". Each upgrade step
  now skips what is already there, and `test/schemas` holds the real schema of every version so
  the upgrade from each one is tested.
- Receipt photos: a shared image was copied into the app the moment it arrived and never deleted.
  It is now copied only when you save the entry, deleted when the entry is deleted (after the Undo
  window), and leftovers are cleaned up when the app starts. A path to a photo that is not on this
  phone (a backup restored on a new phone) is cleared.
- Erase all data also removes the receipt photos and the safety copies kept from earlier restores,
  and the confirmation lists exactly what goes.
- CSV import: an amount cell must be a plain number. `=1+1` used to import as 11.00 and `1e5` as
  15.00; such rows and zero amounts are now skipped, and the report says how many rows were
  skipped, why, and which row numbers. Currency symbols, Indian and Western grouping, European
  decimals and (480.00) negatives still import. Export already neutralised formula-looking text;
  that is now tested for every column.
- A database that cannot be opened showed a spinner for ever. There is now a plain error screen
  with Retry, Copy details (error type and message only) and the location of the two newest
  safety copies. It offers nothing destructive.
- Reminders & alerts: when notifications are blocked for Stax in Android settings, the switches
  read Off and say so, and tapping one asks again or says where to allow it.
- Settings > About > Privacy policy opens the hosted policy in your browser.
- The Month start setting stays hidden: wiring it into every "this month" boundary (queries,
  budgets, widgets, the month switcher) is a larger change than this release takes. The value is
  still read and written in backups, so nothing is lost.
- Android's phone-to-phone transfer copies only small app preferences. Transactions, receipts and
  safety copies are not copied: move them with Back up now and Restore. The privacy policy says so.

### Changed
- Home: "Where it went" is a donut with the month's total in the middle and a legend (colour,
  name, share, amount), largest first. Neutral and small categories gather into one "Everything
  else" row; one that stands alone keeps its own name. The legend drops under the donut on a
  narrow card or at large text. Replaces the stacked bar.
- Activity: opens on the current month instead of everything. A month switcher sits on top (the
  same month Home, Insights and Budgets share) with an All time chip beside it; the summary names
  the month, and an empty month says so. A date range from the filter sheet replaces the month.
- Activity: the All / Expense / Income chips are 48dp pills like the Add screen's.
- Bottom bar: a floating frosted-glass pill, inset from the edges, with a highlight that slides
  behind the chosen tab. The strip around it is transparent: Home, Activity, Insights and Budgets
  scroll under the glass and still end clear of it. Labels stay on every tab and are capped at
  1.3x text so the pill never overflows. The glass is mostly opaque (80% light, 86% dark) because
  idle labels must keep 4.5:1 contrast over whatever blurs behind them, and it turns solid when
  the system asks for high contrast. The chosen label is ink (not lime) in the light theme for
  the same reason.
- Add: the date row's chips (Today, Yesterday, calendar, time) are squarer and shorter, 12dp
  corners and 36dp tall. The tap area is still 48dp.
- Budgets: a "Count toward budget" switch on the Add screen for expenses, on by default. Turn it
  off for a one-off (a trip, a reimbursed bill) and the entry leaves the budget figures: the
  Budgets tab, Home's Left to spend, ring and pace, budget alerts and the widget ring. It still
  counts in Spent, Activity and Insights; Home shows "outside budget" under Spent and Activity
  marks the row. Backups keep it; CSV export does not. The database moves to v7 (one new column,
  every existing entry keeps counting).

### Google Play build
- The Android application id is now `com.markfoundry.stax` (the Kotlin code keeps its `in.stax.stax`
  namespace). It installs next to a build with the old id, not over it: move your data with Back up
  now, then Restore. Anything waiting in To review does not travel in a backup, and receipt photos
  are not in the file; clear the queue first.
- Release builds sign with the upload key in `android/key.properties` when it exists, and stop with
  a plain message if it is incomplete. Without it they use the debug key and print a loud warning.
- Release paperwork drafts (privacy policy, Data safety answers, store listing, releasing steps,
  console checklist) are in `docs/play`.

### Fixed
- Bill reminders: the notification plugin's scheduled-notification receivers were never declared in
  the manifest, so the alarm for a reminder had nothing to deliver to. They are declared now
  (also `RECEIVE_BOOT_COMPLETED`, so reminders survive a restart). Verify on a phone: set a bill
  reminder a minute ahead.
- Home-screen widgets are updated by their full class name, which keeps them updating under the new
  application id.

## 1.3.2+6 - 2026-12-03

Add screen polish, a basic numpad option and a haptics pass. One small schema change (v6: a
Calculator keys setting, on by default, kept in backups).

### Added
- Settings > Calculator keys: switch off the + − × ÷ = keys for a basic numpad (digits, point, 00).
- Add screen: the amount is grouped as you type (12,34,567 or 1,234,567, by currency), sums too.
- Add screen: All opens every category as a grid in a bottom sheet.
- Haptics: one vocabulary (tick for a choice, light for armed, firm for a delete, success, warning,
  error). New ticks on the Spend/Income toggle, account and tag picks, switches, theme and
  currency pickers, onboarding steps and the swipe-to-delete threshold; a firm tap on delete,
  success on saving goals, budgets, tags, categories and recurring entries, a warning on
  refused input and an error when a delete or Undo fails.

### Changed
- Add screen: the title follows Spend or Income; the form rows share one layout (left-aligned,
  the note wraps to three lines, "Paid to" becomes "Received from" for income); the date chips
  lose their tick, Pick date is a calendar button and the time is a small pill, so all four fit
  one line on a normal phone width (the time wraps on a narrow one); the segments are 48dp tall with no tick; "Save & add another" is a quiet text row
  above the pad; more room under the pad for the gesture handle.
- Category row: fades at the edges instead of cutting a chip mid-word, and scrolls back to the
  start when you choose a category so the choice is never off-screen.
- Calculator pad: operator keys get a hairline border; Save is larger.

### Fixed
- The More dropdown ran off the right edge of the screen, had no scrim and covered Save. It is
  now a sheet.

## 1.3.1+5 - 2026-11-28

A UX pass: faster adding, month browsing, clearer Home, a denser Activity list and a few
accessibility fixes. No schema change.

### Added
- Add screen: an in-app amount pad with + − × ÷ and a live "= ₹165" preview (sums are exact to the
  paise), and a Save key that is always on screen. The old number keyboard hid Save behind it.
- Add screen: a new entry starts on the category of your latest entry, with one chip row (the
  selected category first, then your frequent ones, then More). Payee suggestions fill the
  category and account from that payee's last entry, unless you already picked them.
- Add screen: Today, Yesterday and Pick date chips plus a time chip, in place of two dialogs.
- Browse earlier months on Home, Budgets and Insights with the month switcher (back to your first
  transaction). Past months show how they ended (Under by, Over by, On budget) and are read-only.
  The home-screen widgets always show the current month.
- Swipe-delete in Activity is immediate and shows Undo, which restores the entry with its tags.
- Suggest budgets (Budgets): proposes per-category budgets from your last complete months.
- Long-press the app icon for Add expense and Add income.

### Changed
- Activity: titled Activity, one compact card per day with the day's total, and the Spent and
  Received summary says what it covers (All time, a date range, or the filters). Spent and
  Received now follow the filters and search.
- Insights: one top toggle, Spending | Income inside the chart card, a value on every bar, and
  the running month marked "so far". The donut centre shows the full amount.
- Home: the header scrolls away, a time-of-day greeting replaces "Hi there", the pace line reads
  "On track" or "Over pace" with the amount per day, the back-up reminder sits below the main
  number, an empty Savings goals block is one line, and Recent shows signed amounts.
- Budgets: a labelled Edit button and tappable category rows.

### Fixed
- Undo on snackbars was dark green on dark grey and nearly unreadable.
- The bottom tabs and Add button now announce as buttons, with the current tab selected.
- Amounts above ₹999,999,999,999.99 are refused on Add instead of wrapping.

## 1.3.0+4 - 2026-11-28

Backup restore, subscription suggestions, a Quick add widget, widget fixes for Samsung phones,
a month-rollover and money audit, and the leftovers from the 08-16 audit. No schema change.

### Added
- Restore from a backup (Settings > Data > Backup & restore). The file is checked before anything changes, you
  confirm what it holds, and your current data is saved as a safety copy first (the two newest
  are kept). The swap is one transaction: if it fails, nothing on the phone changes. Backups now
  carry tags, goals, settings, merchant rules and capture links, and never include SMS text.
- Home nudges you to back up when you have not in a while.
- Suggested subscriptions: repeating charges from the same merchant show up in Settings and as a
  row on Home, each with Add as recurring or Not a subscription.
- Frequent categories: the Add screen shows chips for the categories you use most.
- Quick add widget (4x1): Expense and Income buttons plus chips for your most-used categories,
  opening Add with the kind and category already set.
- Home-screen widgets update after any change, in any month, and on resume and at midnight.

### Changed
- Widgets size their text from the space they really get, so the This month, Budget and Spend
  trend widgets read properly on Samsung One UI and with a small system font. A widget whose
  data is from an earlier month says so ("Open Stax to update") instead of showing a stale
  amount. The 2x2 widgets show over-budget in the alert colour.
- Category, tag and account names are unique ignoring case. Money under one unit shows its
  paise (₹0.50, not ₹1).
- Release build: R8 keep rules for notifications, home widgets and SMS capture.

### Fixed
- SMS capture: a bank message that says only "debited by 250" (no Rs or rupee sign) was dropped
  before it was read.
- Receipt text pasted or shared in bulk no longer freezes the parser; huge digit runs no longer
  throw.
- Savings goals cannot go below zero. Deleting a transaction by swipe says so and puts the row
  back if the delete fails. Save and delete buttons ignore a second tap.
- The temporary "shared text" snackbar that showed in release builds is gone.
- Small things: 48dp tap targets on colour and icon pickers and the Insights month buttons,
  spoken labels on the calendar heatmap, long profile names, the AED symbol in the currency
  picker, the nearest swatch shown when a saved colour left the palette, and web no longer
  offers notification switches it cannot honour.

#### Month-rollover and money audit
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
