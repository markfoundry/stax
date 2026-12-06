/// The one switch for SMS capture (auto-capture of bank SMS, the To review
/// queue, Import last 90 days, Merchant rules).
///
/// OFF for the first Google Play release. What that means, exactly:
///  - no SMS permission and no receiver in the manifest;
///  - none of the Android SMS classes in the APK (they are in
///    android/app/src/sms, compiled only with the define), and the
///    `in.stax.stax/sms_capture` channel is not registered;
///  - no SMS screen: every way in is behind `kSmsCapture && ...`, a
///    compile-time false, so the compiler drops the Auto-capture, To review
///    and Merchant rules screens from the app.
/// What stays in a default build: the database tables and settings columns
/// for captures (so a backup from an SMS build restores), and the Dart
/// capture service and parser those tables need. The SMS code and its tests
/// stay in the repo and come back with a later update.
///
/// Turn it on by building with the define, nothing else:
///
///   flutter build apk --release --dart-define=STAX_SMS_CAPTURE=true
///
/// The Dart side reads the define here. The Android side reads the same
/// define in android/app/build.gradle.kts and, only then, compiles
/// src/sms and adds the android/sms_capture module (RECEIVE_SMS, READ_SMS
/// and the receiver). test/sms_capture_switch_test.dart keeps the two sides
/// in step; the tests that open SMS screens need the define too:
///
///   flutter test --dart-define=STAX_SMS_CAPTURE=true
///
/// Before shipping it on, Play needs the SMS permission declaration and an
/// updated privacy policy and Data safety form (see docs/play/RELEASING.md).
const bool kSmsCapture = bool.fromEnvironment('STAX_SMS_CAPTURE');
