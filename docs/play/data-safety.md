# Data safety form (draft)

Answers for Play Console > App content > Data safety. Each answer has the
evidence in the code in one line. Re-check the evidence on the build you
upload, and `[verify in Play Console]` any wording that looks different from
the form you see today.

## Permissions in the shipped build (the evidence for everything below)

From `aapt2 dump permissions app-release.apk` on the default build (SMS
switch off, applicationId `com.markfoundry.stax`):

| Permission | Why it is there |
|---|---|
| `POST_NOTIFICATIONS` | budget alerts and bill reminders (app manifest) |
| `RECEIVE_BOOT_COMPLETED` | re-schedule bill reminders after a restart (app manifest) |
| `VIBRATE` | notification vibration (flutter_local_notifications) |
| `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `FOREGROUND_SERVICE` | pulled in by AndroidX WorkManager, a dependency of the home-screen widget plugin. Stax schedules no work with it. ACCESS_NETWORK_STATE reads the connection state; it does not allow a connection |
| `com.markfoundry.stax.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | AndroidX internal, a permission only this app can hold |

Not present: `INTERNET`, any SMS permission, contacts, location, camera,
microphone, storage or media permissions, `AD_ID`, exact alarm permissions.

## Data collection and sharing

| Question | Answer | Evidence |
|---|---|---|
| Does your app collect or share any of the required user data types? | No | The release manifest has no `INTERNET` permission, so the app cannot send anything off the phone. No code under `lib/` opens a network connection: the only URL is a `url_launcher` link to `https://github.com/Priyans-hu` that opens in the phone's browser when the user taps the creator's name (`lib/ui/screens/settings/settings_screen.dart`). |
| Does your app use analytics, ads, crash reporting or other third-party SDKs that collect data? | No | `pubspec.yaml` has none. `pubspec.lock` lists `http` and `web_socket_channel` only as transitive packages that no app code imports, and without `INTERNET` they cannot connect. |
| Is any data shared with third parties? | No | Same evidence. The share sheet is only used when the user taps Back up now, Export CSV or the monthly report, and the user picks where it goes (`BackupService.shareBackup`, `CsvExportService.shareCsv`, `Printing.sharePdf`). `[verify in Play Console]` that Google treats a user-initiated share as not "sharing". |

Data types, one by one (select none of them as collected):

| Data type | Collected | Shared | Evidence |
|---|---|---|---|
| Personal info (name, email, address, phone, ...) | No | No | The only name is the optional display name, stored in the local database (`settings` table) |
| Financial info (transactions, budgets, account balances) | No | No | User-entered, stored in `stax.sqlite` in app storage (`lib/data/local/connection/native.dart`), never transmitted. `[verify in Play Console]` the on-device-only wording in the help text |
| Location | No | No | No location permission, no location package |
| Messages (SMS, emails) | No | No | No SMS permission, receiver or UI in this build (`android/sms_capture` is not included) |
| Photos and videos | No | No | Only an image the user shares into Stax and then saves with an entry is copied to private app storage; no media permission (`receipt_store.dart`) |
| Contacts, calendar, files and docs, audio, health, web history, app activity, device or other IDs | No | No | No permission, no package |

## Security practices

| Question | Answer | Evidence |
|---|---|---|
| Is all of the user data encrypted in transit? | Not applicable (nothing is transmitted). If the console forces a choice, pick what it allows for "no data collected" | No network permission |
| Can users request that data be deleted? | Not applicable (no data is collected). In practice: uninstall, Clear storage, or Settings > Erase all data (removes transactions, budgets, recurring entries, receipt photos and the pre-restore safety copies; keeps accounts, tags, goals and settings, see the privacy policy) | `eraseEverything` in `erase_service.dart` |
| Committed to the Play Families Policy? | No (not a children's app) | Target audience 18 and over |
| Independent security review? | No | none done |

## Related declarations

- Advertising ID: No. No ads SDK and no `AD_ID` permission in the manifest.
- Android's own cloud backup: off. `android:allowBackup="false"` and
  `res/xml/data_extraction_rules.xml` excludes everything from `cloud-backup`.
  Phone-to-phone `device-transfer` copies shared preferences only (small
  bookkeeping values). The database, receipt photos and safety copies live in
  `app_flutter`, which no rule includes, so they are not transferred; the
  user moves them with Settings > Back up now and Restore.
- Privacy policy URL: https://markfoundry.github.io/stax/privacy/, text in `privacy-policy.md`.

## Keep this form true

Re-run `aapt2 dump permissions` on every release. A new permission, a new
dependency that talks to the network, or turning on SMS capture
(`--dart-define=STAX_SMS_CAPTURE=true`) changes these answers, the privacy
policy and the store description. Update them before that build ships.
