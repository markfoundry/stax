<p align="center">
  <img src="docs/brand/icon.png" width="120" alt="Stax icon">
</p>

<h1 align="center">Stax</h1>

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
- Multiple currencies, dark / light theme, first-run onboarding

## Privacy

All data lives in a local SQLite database on the device. Stax makes no network
calls, has no analytics or backend, and the release build has no internet
permission. It asks for no camera, location, contacts or SMS permission. Its
permissions are for notifications (the budget alerts and bill reminders you
switch on) and what those need, such as re-scheduling after a restart; the full
list is in [`docs/play/data-safety.md`](docs/play/data-safety.md). Draft Play
Store paperwork, including the privacy policy, is in [`docs/play`](docs/play).

## Planned

Opt-in capture of bank SMS into a To review inbox is planned for a later
update. It is not in the first Play version: that build has no SMS permission,
receiver or screen. The code stays in the repo behind one build switch
(`--dart-define=STAX_SMS_CAPTURE=true`, see `lib/utils/sms_capture_switch.dart`).

## Build

Requires Flutter 3.47.0 or newer (CI uses 3.47.0). From the repository root:

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
```

The Android application id is `com.markfoundry.stax`. Without
`android/key.properties` the release build is signed with the debug key and
prints a warning; that is fine for local use only. For Google Play (upload
key, `flutter build appbundle --release`, version rules), see
[`docs/play/RELEASING.md`](docs/play/RELEASING.md).

## Licence

The code is (c) 2026 Priyanshu Garg, under the [PolyForm Strict License 1.0.0](LICENSE): personal and other noncommercial use is fine. Sharing it or changing it is not, unless the owner agrees; a pull request to `main` is always welcome (see [`CONTRIBUTING.md`](CONTRIBUTING.md)).

Created by [Priyans-hu](https://github.com/Priyans-hu).
