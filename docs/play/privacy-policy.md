# Stax privacy policy

**Last updated:** 6 December 2026  
**App:** Stax (Android), package `com.markfoundry.stax`  
**Developer:** Priyanshu Garg

Stax is an expense tracker. It keeps your data on your phone. This page says
what Stax stores, what it never collects, and how you remove it.

## In short

- Everything you enter stays in a database on your phone.
- Stax has no account, no server, no ads, no analytics and no crash reporting.
- The Stax release has no internet permission, so it cannot send your data
  anywhere.

## What Stax stores, on your phone only

- What you enter: transactions (amount, income or expense, category, date, and
  an optional payee, note, account and tags), budgets, recurring entries,
  savings goals, accounts and categories.
- Settings: the name you choose to show, currency, theme, the day your month
  starts, and your alert and reminder switches.
- Receipt photos: only if you share an image into Stax and then save the
  entry. A copy is saved in Stax's private storage and its file path is kept
  with the entry. Closing the screen without saving keeps nothing, and the
  copy is deleted when you delete the entry. Stax keeps the photo but does not
  show it on any screen yet.
- Small bookkeeping values: when you last backed up, which budget alerts have
  already fired, which suggestions you dismissed, the figures shown on your
  home-screen widgets, and the bill reminders waiting to be shown (payee and
  amount).
- A safety copy of your data (a JSON file) that Stax writes on the phone just
  before a restore. The two newest are kept.

This data sits in Stax's private app storage. Other apps cannot read it unless
the phone is rooted.

## What Stax never collects

Your name or email (unless you type a name into the Name field, which stays on
the phone), phone number, contacts, location, camera or microphone input,
messages, call history, device identifiers, advertising ID, usage analytics or
crash reports. Stax does not ask for permission to any of these.

## Permissions

Stax does not ask for internet, SMS, contacts, location, camera, microphone or
storage access. What it does declare:

- Notifications (Android 13 and later): Stax shows the budget alerts and bill
  reminders you switch on. They are scheduled and shown on the phone, with no
  server involved.
- Run at startup and vibrate: so a scheduled reminder survives a restart, and
  a notification can vibrate.
- A few permissions that come with Android's WorkManager library inside the
  widget support (keep the device awake briefly, read whether the phone is
  online, run a foreground service). Stax does not use them to send or read
  anything. The exact list is in `data-safety.md`.

## Network

The release build declares no internet permission. Two links in Settings open
in your browser: the creator's name (`github.com/Priyans-hu`) and About >
Privacy policy (this page). That is your browser's connection, not Stax's.

## Backup, export and sharing

Stax shares data only when you ask, through Android's share sheet, and you
choose the destination (Drive, email, a file manager). Stax cannot see what
the other app does with the file.

- Back up now: a JSON file with your categories, accounts, transactions
  (amount, type, category, account, payee, note, date, how it was added, the
  receipt file path), tags, budgets, recurring entries, savings goals, and your
  settings (name, currency, month start day, theme, alert switches). Receipt
  photos are not inside the file. If you restored a backup from a build with
  SMS capture, the file also carries that build's merchant rules and the last
  four digits linked to an account; this build keeps them but does not show
  or use them.
- Export CSV: one row per transaction with date, type, amount, category,
  account, payee, note and origin (manual, scan or share; an entry restored
  from a backup made by a build with SMS capture can also say sms).
- Monthly report: a PDF for one month with the category breakdown, budget
  status, top payees, a 6-month trend, and optionally every transaction of
  that month.

These files are not encrypted. Keep them somewhere you trust.

Android's automatic cloud backup is switched off for Stax, so nothing goes to
your Google account on its own. When you set up a new phone with Android's
phone-to-phone transfer, Android may copy only Stax's small bookkeeping values
(listed above). Your transactions, the settings stored with them, receipt
photos and safety copies are not copied. To move them, use Settings > Back up
now on the old phone and Settings > Restore on the new one (a JSON file).

Restore: you pick a Stax JSON file. Stax checks it, saves a safety copy, and
replaces the data on the phone.

Receipt photos are not in a backup file or in a safety copy. A restore brings
back your entries, not their photos, and that includes restoring a safety
copy. A photo that no entry uses any more is deleted the next time Stax starts.

## Deleting your data

- One entry: swipe it away or open it and delete.
- Settings > Erase all data: removes your transactions, budgets and recurring
  entries, every receipt photo, and the safety copies kept from earlier
  restores, and resets categories to the defaults. The confirmation lists the
  same things before anything is deleted. It keeps your accounts, tags,
  savings goals, name and settings.
- Everything: uninstall Stax, or open Android Settings > Apps > Stax > Storage
  and choose Clear storage. This removes the database, receipt copies, safety
  copies and settings.
- Files you shared out (backups, CSV, PDF) live where you saved them. Delete
  them there.

## Children

Stax is not made for children. It collects nothing from anyone.

## Changes

If a future version changes what Stax does with your data, this page will be
updated before that version is released, and the date above will change.

## Contact

- Questions or requests: https://github.com/markfoundry/stax/issues
