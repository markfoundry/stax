# Store listing (draft)

Draft for the Play Console "Main store listing" and the App content forms.
Every claim here was checked against the code at the time of writing. Items
marked `[owner to confirm]` are the owner's call, and items marked
`[verify in Play Console]` depend on wording Google changes, so read the form
as it is today before answering.

## Title (30 characters max)

`Stax: Private Expense Tracker` (29 characters) `[owner to confirm the app name]`

The app label inside the app is `Stax`.

## Short description (80 characters max)

`Private expense tracker. Budgets, charts and widgets. Stays on your phone.` (74 characters)

## Full description (4000 characters max)

```
Stax is a private expense tracker for your phone. Log what you spend and earn, set budgets, and see where your money goes. Everything is stored on your phone. There is no account to make, no ads, and no tracking.

LOG IN SECONDS
- An amount pad that does sums (120+45) so you can add up a bill as you type
- Today and Yesterday chips, categories, tags, a payee and a note
- Your last category is the default, and payee suggestions fill in the category and account
- Swipe an entry away and tap Undo if it was a slip
- Long-press the app icon to jump straight to Add expense or Add income
- Share a payment text or a receipt photo into Stax from another app to start an entry

KNOW WHAT IS LEFT
- Home shows what is left to spend this month, with a pace marker on the budget ring
- Budgets for the whole month and for single categories
- Optional alerts when a budget is close or over, and reminders before a recurring bill is due
- Recurring entries for rent, subscriptions and salary
- Savings goals with a target and a deadline

SEE WHERE IT WENT
- Monthly trends and a category donut
- Spending against income
- A calendar view of busy days
- Page back month by month to your first entry

HOME-SCREEN WIDGETS
- This month, budget, spend trend and quick add, in compact and larger sizes

YOURS TO KEEP
- Backup and restore as a JSON file you choose where to save
- Import and export transactions as CSV
- Share a monthly report as a PDF
- Light and dark themes, and many currencies

PRIVATE BY DESIGN
- No account, no ads, no analytics, no crash reporting
- Stax has no internet permission, so it cannot send your data anywhere
- Android's automatic cloud backup is switched off for Stax
- No SMS, contacts, location, camera, microphone or storage access. Notifications are used for the alerts and reminders you turn on

Stax is source-available: the code is public at https://github.com/markfoundry/stax. Questions and bug reports are welcome on the issues page.
```

Check the length before pasting (the text above is about 1,900 characters).
`[owner to confirm]` whether the app is free, and the wording of the last
paragraph (the licence is PolyForm Strict, so say "source-available", not
"open source").

## Category and tags

- Category: Finance `[verify in Play Console]`. Productivity is the other
  honest choice. Finance means the Financial features form below applies.
- Tags: pick up to five from the list Play shows, for example budgeting,
  expense tracking, personal finance, money management `[verify in Play Console]`.

## Contact details (store listing)

- Website: https://github.com/markfoundry/stax
- Email: `[contact email]`
- Privacy policy URL: https://markfoundry.github.io/stax/privacy/ (host `privacy-policy.md`
  on a public page first, see CHECKLIST.md)

## Content rating questionnaire (IARC)

Suggested answers, based on what the app does. `[verify in Play Console]` for
the exact category names and questions.

- Category: Utility, Productivity, Communication, or Other
- Violence, blood, fear, sexual content, nudity: No
- Profanity or crude humour: No
- Controlled substances (drugs, alcohol, tobacco): No
- Gambling or simulated gambling: No
- User-generated content, or users interacting or exchanging content: No
  (single-user app, no accounts, nothing is posted)
- Shares the user's location with others: No (no location access)
- Lets users make purchases of digital goods: No (no billing library)
- Unrestricted internet access or a web browser: No (no internet permission;
  tapping the creator's name in Settings opens the phone's own browser)
- Expected result: lowest age band (Everyone / PEGI 3 or similar)

## Target audience

- Age groups: 18 and over `[owner to confirm]`. Stax is a money tool for
  adults and is not designed for children.
- Appeals to children: No. Families Policy does not apply.

## Financial features declaration

Stax records amounts the user types in. It does not move money, lend, hold
funds, give investment advice, connect to a bank or read bank messages (this
version).

- Suggested answer: the app has no financial features in the sense of the
  form (no banking, loans, payments, investing, insurance, crypto).
  If the form lists "personal finance management" or "other", choose that
  and describe it as a manual expense and budget tracker with no money
  movement. `[verify in Play Console]`
- Not an instant-loan or personal-loan app. Not a government app.

## Other App content answers

- Ads: No ads
- App access: no login, everything is available on first open
- News app: No
- Health apps, COVID-19 apps, government apps: No
- Advertising ID: not used (the release manifest has no AD_ID permission)
- Data safety: see `data-safety.md`
- Privacy policy: see `privacy-policy.md`

## Graphics

| Asset | Source | Notes |
|---|---|---|
| App icon 512x512 | `assets/icon/icon.png` | check the file is 512x512, 32-bit PNG, under 1 MB; export a copy if not |
| Feature graphic 1024x500 | none yet | owner to make `[owner to confirm]` |
| Phone screenshots (2 to 8) | `docs/screenshots` | see below |

### Screenshots (docs/screenshots, demo data only)

All eight were opened and checked: demo name and made-up amounts, no SMS
screen, no review queue, no real account data.

1. `home-dark.png` (Home, left to spend)
2. `add-dark.png` (Add entry)
3. `insights-dark.png` (Insights)
4. `home-light.png`
5. `add-light.png`
6. `insights-light.png`
7. `widget-this-month-dark.png` (widget, 720x600, use as a widget shot)
8. `widget-this-month-light.png`

Heads up: these were taken on version 1.1. Home has since changed (donut
legend instead of the stacked bar, floating glass bottom bar, Count toward
budget switch on Add, Activity month switcher). Retake them on the build you
upload so the listing matches the app. They are 720x1600, which meets Play's
size rules for phone screenshots. The status bar shows a device clock and
icons; crop or retake with a clean status bar if you prefer.
