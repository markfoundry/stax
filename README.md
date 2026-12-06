# Stax

A private, on-device expense tracker for Android. Log spending and income, set
budgets, and see where your money goes, with everything stored locally on your
phone. No account, no cloud, minimal permissions.

Website: <https://markfoundry.github.io/stax/>

## What's new in 1.1

- Home answers "Left to spend", with a pace tick on the budget ring and one pace sentence
- Where it went: your month's categories as a donut with a legend (shipped in 1.1 as a stacked bar)
- The Settle: saving an expense rolls the totals and sweeps the ring (reduced motion respected)
- Clearer colors: lime for actions, indigo for budgets, copper and red for warnings; see [CHANGELOG](CHANGELOG.md)

![Home](docs/screenshots/home-dark.png) ![Insights](docs/screenshots/insights-dark.png) ![Add](docs/screenshots/add-dark.png)

## Features

- Fast manual entry: an in-app amount pad that does sums (120+45, or a basic numpad in Settings), your last-used category as the default,
  payee suggestions that fill the category and account, Today / Yesterday date chips, and Save always in reach
- Swipe a transaction away and Undo it; long-press the app icon for Add expense or Add income
- Budgets (overall and per category) with progress tracking
- Analytics: monthly trends, category breakdown, spending vs income
- Month by month: page Home, Insights and Budgets back to your first transaction (past months are read-only; the home-screen widgets always show this month)
- Recurring entries
- Full backup and restore (JSON, never includes SMS text), CSV import / export
- Home-screen widgets (this month, budget, spend trend, quick add)
- Share a payment receipt or text into Stax to log it
- Opt-in auto-capture of bank SMS into a To review inbox
- Multiple currencies, dark / light theme, first-run onboarding

## Privacy

All data lives in a local SQLite database on the device. Stax makes no network
calls and has no analytics or backend, and it requests no camera, location or
contacts permissions. SMS access is opt-in only (see below).

## Auto-capture from bank SMS (opt-in)

Off by default. Turn it on in Settings > Auto-capture; Stax shows what it reads
first and asks for the SMS permission only after you agree.

- Reads only SMS from bank-style sender IDs (like AX-HDFCBK), never 10-digit
  contact numbers.
- Keeps amount, type, merchant, account last-4 and time. Each capture waits in
  To review. The SMS text is held on the phone only until Stax reads out the
  amount (usually the next time you open it), then deleted; turning capture
  off deletes any held text. It is never in a backup or CSV export.
- Nothing leaves the phone.
- Optional Import last 90 days: asks to read SMS at that moment, reads only
  bank-style sender IDs (never chats) and puts each match in To review. Running
  it again adds nothing twice.
- Merchant rules lists what Stax learned per merchant; turn auto-add off or
  forget a merchant there.
- Android 13+ sideloads: if the permission is blocked, open App info > three
  dots > Allow restricted settings, then try again.
- Emulator test: `adb emu sms send AX-HDFCBK "Rs 250.00 debited from A/c XX1234 to VPA swiggy@icici UPI Ref 123456789012"`

## Build

Requires the Flutter stable SDK. From `app/`:

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

## Licence

The code is (c) 2026 Priyanshu Garg, under the [PolyForm Strict License 1.0.0](LICENSE): personal and other noncommercial use is fine. Sharing it or changing it is not, unless the owner agrees; a pull request to `main` is always welcome (see [`CONTRIBUTING.md`](CONTRIBUTING.md)).

Created by [Priyans-hu](https://github.com/Priyans-hu).
