# Play Console checklist

Tick each box when it is done in Play Console. Section names change; if one is
missing, look for the nearest match `[verify in Play Console]`. Text to paste
is in `store-listing.md`, `data-safety.md` and `privacy-policy.md`.

## Account and app

- [ ] Developer account created and identity verified (name, address, phone, email)
- [ ] Payments profile set up (needed even for a free app if you may charge later)
- [ ] Create app: name, default language, App (not Game), Free, accept declarations
- [ ] Decide the app name and the contact email `[owner to confirm]`
- [ ] Applicant type noted (personal or organisation): it decides the closed-test rule

## Before the first upload

- [ ] Upload keystore created and backed up (`RELEASING.md` steps 1 and 2)
- [ ] `flutter build appbundle --release` signed with the upload key, not the debug key
- [ ] `aapt2 dump permissions` shows no SMS permission and no INTERNET
- [ ] versionCode higher than anything uploaded before
- [ ] Privacy policy hosted at https://markfoundry.github.io/stax/privacy/ (Play needs a URL, not a file). The app links to the same address from Settings > About > Privacy policy, so check it loads before the build goes out

## Set up your app (App content)

- [ ] Privacy policy: paste https://markfoundry.github.io/stax/privacy/
- [ ] App access: all functionality available without login
- [ ] Ads: the app contains no ads
- [ ] Content rating: run the IARC questionnaire (answers in `store-listing.md`)
- [ ] Target audience and content: 18 and over, not for children
- [ ] News app: No
- [ ] COVID-19 contact tracing and status apps: No
- [ ] Data safety form (answers in `data-safety.md`)
- [ ] Government apps: No
- [ ] Financial features declaration (see `store-listing.md`)
- [ ] Health apps: No
- [ ] Advertising ID declaration: the app does not use it
- [ ] Permissions declarations: re-check `aapt2 dump permissions`. Foreground service: the manifest has `FOREGROUND_SERVICE`, which comes from WorkManager (the widget plugin); the app starts no foreground service. If Play Console asks for a foreground service declaration, answer from that `[verify in Play Console]`. Dropping WorkManager's permissions is possible but untested
- [ ] Exact alarms declaration: not needed if the manifest has no SCHEDULE_EXACT_ALARM or USE_EXACT_ALARM (the app schedules inexact notifications)

## Store listing

- [ ] App category and tags
- [ ] Short description (80) and full description (4000)
- [ ] Contact details: email, website
- [ ] App icon 512x512
- [ ] Feature graphic 1024x500 (still to be made)
- [ ] Phone screenshots (2 to 8), retaken on the build you ship
- [ ] Tablet screenshots (7 inch and 10 inch) if you want tablet listing `[verify in Play Console]`
- [ ] Translations, if any (optional)

## Testing and release

- [ ] Internal testing release uploaded and installed from Play
- [ ] Manual checks from `RELEASING.md` step 6 pass on the Play-installed build
- [ ] Closed test with the required testers for the required days `[verify in Play Console]`
- [ ] Apply for production access (if the console asks)
- [ ] Pre-launch report reviewed (Play runs the app on test devices)
- [ ] Production release created, rollout percentage chosen
- [ ] Countries and regions chosen
- [ ] Release notes written (from `CHANGELOG.md`)

## After release

- [ ] Install from the public Play listing and run the manual checks again
- [ ] Watch Android vitals and reviews for the first week
- [ ] Keep the upload key, passwords and a copy of every shipped `.aab`
