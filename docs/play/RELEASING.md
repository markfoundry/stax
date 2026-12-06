# Releasing Stax to Google Play

Draft steps. Items marked `[verify in Play Console]` are rules Google changes,
so read the current screen or help page before relying on them.

App id: `com.markfoundry.stax` (permanent once the first upload is in Play).

## 0. Before every release

Build with Flutter 3.47.0 or newer (CI uses 3.47.0).

```bash
flutter pub get
flutter analyze
flutter test
git grep -nE '^(<<<<<<<|=======|>>>>>>>)' ; echo "conflict markers: $?  (1 means none)"
gitleaks detect --source . --no-banner --redact
```

The shipped build must have no SMS. After building, check it (see step 4).

## 1. Create the upload keystore (once)

Keep it outside the repository. `*.jks`, `*.keystore`, `*.p12`, `*.pfx` and
`key.properties` are in `.gitignore`; never commit them. (`keytool` writes a
PKCS12 file when `-storetype` is left out, whatever the file is named.)

```bash
mkdir -p ~/keys/stax
keytool -genkeypair -v \
  -keystore ~/keys/stax/stax-upload.jks \
  -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload
```

`keytool` asks for a store password, a key password and your name details.
Use long random passwords from a password manager.

Create `android/key.properties` (also ignored by git):

```properties
storeFile=<absolute path to the .jks file>
storePassword=<your store password>
keyAlias=upload
keyPassword=<your key password>
```

`storeFile` may also be relative to the `android/` folder. If the file exists,
the release build signs with it, and the build stops with an error when a key
is missing or the keystore file is not found. Without the file the release
build falls back to the debug key and prints a loud warning. A debug-signed
bundle is for local testing only: Play rejects it.

## 2. Back up the key

- Store the `.jks` file and both passwords in a password manager, and keep one
  offline copy (an encrypted drive).
- With Play App Signing, losing the upload key is recoverable: Play support can
  register a new upload key after you prove ownership of the account. Without
  a backup it still costs days. `[verify in Play Console]`
- Never put the keystore, `key.properties` or the passwords in a chat, an
  issue or a commit.

## 3. Versions

Version comes from `pubspec.yaml`: `version: 1.4.0+7`.

- `1.4.0` becomes `versionName` (what users see).
- `7` becomes `versionCode` (what Play compares).
- `flutter build ... --build-name=X --build-number=N` overrides both.

**versionCode must go up on every upload to Play**, including uploads to
internal and closed testing. Play rejects a bundle whose code was already
used, even if that upload was never released. versionName may stay the same.

The repo is at `1.4.0+7`, the first Play version. The last sideloaded build
was `1.3.2+6` under the old application id. If `7` has already been uploaded
to any Play track, bump the build number before the next upload.

To cut a release:

1. Pick the next version, for example `1.4.1+8`.
2. Change `version:` in `pubspec.yaml` and `kAppVersion` in
   `lib/utils/app_info.dart` together (`test/app_info_test.dart` fails if
   they differ).
3. Move the Unreleased notes in `CHANGELOG.md` under the new version heading.
4. Commit, then build.

## 4. Build the bundle

```bash
flutter build appbundle --release
# output: build/app/outputs/bundle/release/app-release.aab
```

Check the signature is yours, not the debug key:

```bash
jarsigner -verify -verbose -certs build/app/outputs/bundle/release/app-release.aab | head -20
keytool -printcert -jarfile build/app/outputs/bundle/release/app-release.aab
```

For a quick local install test, an APK is easier:

```bash
flutter build apk --release --target-platform android-arm64
~/Library/Android/sdk/build-tools/36.0.0/aapt2 dump permissions build/app/outputs/flutter-apk/app-release.apk
~/Library/Android/sdk/build-tools/36.0.0/aapt2 dump badging build/app/outputs/flutter-apk/app-release.apk | head -3
~/Library/Android/sdk/build-tools/36.0.0/apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

Expected: package `com.markfoundry.stax`, no SMS permission, no INTERNET.

Do not add `--split-per-abi` to a build you mean to install on a phone that
will later update from Play. With that flag Flutter adds an ABI offset to the
version code (arm64 becomes 2000 + the build number, so `+7` is 2007), while
the Play bundle uses the plain build number (7). Android refuses to install a
lower code over a higher one, so Play could never update such a sideload: it
would have to be uninstalled first, which deletes its data. The command above
(no split) gives the same version code as the Play build.
Permissions this build lists: see `data-safety.md`. Anything new there means
the privacy policy and Data safety form need a look.

### Bill reminders: check on a real phone

`test/android_manifest_notifications_test.dart` proves the two receivers and
the boot permission are declared. It cannot prove a reminder is delivered.
Do this once per release on a phone, with the release build installed:

1. Allow notifications for Stax. In Settings > Recurring entries add an entry
   due tomorrow, turn Bill reminders on with "1 day before", then set the
   phone's clock so the reminder time is one minute ahead (or wait for it).
2. Lock the phone and leave it alone. The reminder must appear on the lock
   screen within about two minutes of its time, with the payee and amount.
3. Add a second entry the same way, then restart the phone before its
   reminder time and do not open Stax.
4. After the restart, lock the phone and wait. The second reminder must
   still appear. If it only appears after Stax is opened, the boot receiver
   is not working: do not ship.

Set the clock back to automatic afterwards.

## 5. Play App Signing

New apps are enrolled in Play App Signing when you create the first release
`[verify in Play Console]`. Google keeps the app signing key and re-signs what
you upload; your keystore is only the upload key. Do not enrol an existing
key you also use elsewhere.

## 6. Internal testing

1. Play Console > Create app (name, default language, app or game, free or
   paid, accept the declarations).
2. Testing > Internal testing > Testers: make an email list and add yourself.
3. Create new release > upload `app-release.aab` > release notes > Save >
   Review > Start rollout to internal testing.
4. Open the opt-in link on a test phone with a tester account, install from
   Play, and run the manual checks below.
5. The first upload usually needs the App content forms from `CHECKLIST.md`
   before a production release, but not for internal testing.

Manual checks on the Play-installed build:

- Cold start, onboarding, add an entry, set a budget
- Long-press the icon: Add expense and Add income shortcuts open Add
- Add each home-screen widget, add an entry, the widget updates; tap it, Add opens
- Share a text and an image from another app into Stax: Add opens prefilled
- Notifications prompt on Android 13+, budget alert and bill reminder fire
- Back up now, then Restore from that file
- No SMS prompt, no Auto-capture row in Settings, no To review card

## 7. Closed test, then production

A personal developer account created after November 2023 may need a closed
test with a minimum number of testers (it was 12) opted in for 14 continuous
days before you can apply for production access. Verify the current rule in
Play Console (Dashboard > "Set up your app" and the Testing section). Accounts
created as an organisation, or before that date, may be exempt.

1. Testing > Closed testing > create a track > add 12 or more tester emails
   (a Google Group works) > upload the same or a newer bundle > roll out.
2. Send testers the opt-in link. They must stay opted in for the whole period.
3. When the console shows the requirement met, apply for production access,
   answer the questions about the test, and wait for review.
4. Production > Create new release. Pick the bundle from the library (the
   one already tested), add notes, roll out. Start with a staged percentage if
   you like.

## 8. Bringing SMS capture back later

SMS capture is off in the Play build and lives behind one switch:
`lib/utils/sms_capture_switch.dart`. To build it in:

```bash
flutter build appbundle --release --dart-define=STAX_SMS_CAPTURE=true
```

That one define compiles the Dart SMS screens in, makes Gradle compile the
Android SMS classes (`android/app/src/sms`) and add the `android/sms_capture`
module (RECEIVE_SMS, READ_SMS and the receiver). A default build has none of
the three. Before you upload such a build:

- Complete Play's SMS and call log permissions declaration and wait for
  approval `[verify in Play Console]`. Play only allows SMS permissions for a
  small set of core uses, so check that a finance tracker qualifies first.
- Update the privacy policy, the Data safety form and the store description.
- Run the SMS tests with the define:
  `flutter test --dart-define=STAX_SMS_CAPTURE=true`.

## 9. If something goes wrong

- Upload rejected for versionCode: bump the number after the `+` and rebuild.
- Upload rejected as debug-signed: `android/key.properties` is missing or
  wrong, the build fell back to the debug key.
- Play rejects a permission: run the `aapt2 dump permissions` step above and
  compare with the Data safety form.

## 10. Moving your own data from the old app id

Builds before the Play release use the id `in.stax.stax`. The Play app is
`com.markfoundry.stax`, a different app to Android: it installs next to the old
one and cannot read its data. Move it once with Stax's own backup.

1. In the old app, turn Auto-capture OFF first (Settings > Auto-capture). The
   old app keeps its SMS receiver until it is uninstalled, so a bank SMS that
   arrives after the backup would land only in the old app's queue and be
   lost. Then open To review and Add or Dismiss everything, and confirm it is
   empty: the queue is not in a backup, so anything left there is lost.
2. Settings > Backup & restore > Back up now, and save the file somewhere you
   can reach from the new app (Files, Drive, email to yourself). Note how
   many transactions the old app holds; the restore summary should match.
3. Install the new app from the Play test track. Finish onboarding with any
   name and currency; the restore overwrites them.
4. Settings > Backup & restore > Restore from backup, pick the `.json` file,
   check the counts in the confirm box, confirm.
5. Compare Home, Activity, Insights and Budgets with the old app. Keep the old
   app until they match, then uninstall it.

What moves: categories, accounts, transactions (with their SMS, scan or share
origin), tags, budgets, recurring entries, savings goals, name, currency, month
start day, theme, alert and reminder switches, the Calculator keys setting.

Also moved, though the no-SMS build has no screen for them: merchant rules
(merchant names, trusted sender ids, amount caps) and the card last-4 to
account links from Auto-capture. They are restored into the database, cannot
be seen or edited in this build, and are written into every backup you make
from it. Settings > Erase all data removes them. They come back into use if a
later build turns SMS capture on.

What does not move, and what to do:

- To review queue: cleared on restore (step 1 avoids losing real entries).
- SMS capture switch and the 90-day import marker: device state, off here.
- Receipt photos: they are not in the backup file. The restored entries carry
  the old app's file path; the new app clears a path whose picture is not on
  the phone the next time it starts, so the entries stay and the pictures
  stay behind in the old app.
- Home-screen widgets: add them again. Allow notifications again (Android 13+).
- Small app memory: which budget alerts already fired this month (one alert may
  repeat), dismissed subscription suggestions, the backup reminder state.
- Safety copies the old app wrote before earlier restores.

A safety copy holds entries, not receipt photos. After a restore, the next
start deletes the photos no entry uses any more, so restoring that safety copy
later brings the entries back without their photos. The app does not show
receipt photos on any screen yet.
