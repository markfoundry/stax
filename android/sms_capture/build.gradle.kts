// SMS capture's Android manifest entries: RECEIVE_SMS, READ_SMS and the
// SmsCaptureReceiver (plus the adb-only debug receiver in debug builds).
//
// Manifest only, no code: the classes stay in :app (in.stax.stax.sms).
// :app depends on this module only when built with
//   --dart-define=STAX_SMS_CAPTURE=true
// (see app/build.gradle.kts and lib/utils/sms_capture_switch.dart), so a
// default build, the one uploaded to Play, has no SMS permission or receiver.
plugins {
    id("com.android.library")
}

android {
    namespace = "in.stax.stax.sms_capture"
    compileSdk = 37

    defaultConfig {
        minSdk = 21
    }
}
