/// The one switch for SMS capture (auto-capture of bank SMS, the To review
/// queue, Import last 90 days, Merchant rules).
///
/// OFF for the first Google Play release: the shipped app has no SMS
/// permission, receiver, notification or screen. The SMS code, its data
/// tables and its tests stay in the repo and come back with a later update.
///
/// Turn it on by building with the define, nothing else:
///
///   flutter build apk --release --dart-define=STAX_SMS_CAPTURE=true
///
/// The Dart side reads the define here. The Android side reads the same
/// define in android/app/build.gradle.kts and, only then, adds the
/// android/sms_capture module (RECEIVE_SMS, READ_SMS and the receiver).
/// test/sms_capture_switch_test.dart keeps the two sides in step.
///
/// Before shipping it on, Play needs the SMS permission declaration and an
/// updated privacy policy and Data safety form (see docs/play/RELEASING.md).
const bool kSmsCapture = bool.fromEnvironment('STAX_SMS_CAPTURE');
