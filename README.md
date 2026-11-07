# Stax

A private, on-device expense tracker for Android. Log spending and income, set
budgets, and see where your money goes, with everything stored locally on your
phone. No account, no cloud, minimal permissions.

## What's new in 1.1

- Home answers "Left to spend", with a pace tick on the budget ring and one pace sentence
- The Stack: your month as one column of category slabs, with a budget ceiling
- The Settle: saving an expense rolls the totals and sweeps the ring (reduced motion respected)
- Clearer colors: lime for actions, indigo for budgets, copper and red for warnings; see [CHANGELOG](CHANGELOG.md)

![Home](docs/screenshots/home-dark.png) ![Insights](docs/screenshots/insights-dark.png) ![Add](docs/screenshots/add-dark.png)

## Features

- Fast manual entry with categories, accounts, payee and notes
- Budgets (overall and per category) with progress tracking
- Analytics: monthly trends, category breakdown, spending vs income
- Recurring entries
- CSV import / export and backup
- Home-screen widgets (this month, budget, spend trend)
- Share a payment receipt or text into Stax to log it
- Multiple currencies, dark / light theme, first-run onboarding

## Privacy

All data lives in a local SQLite database on the device. Stax makes no network
calls and has no analytics or backend, and it requests no SMS, camera, location
or contacts permissions.

## Build

Requires the Flutter stable SDK. From `app/`:

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

## License

Proprietary. All rights reserved. See [LICENSE](LICENSE).

Created by [Priyans-hu](https://github.com/Priyans-hu).
