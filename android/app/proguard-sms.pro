# Used only when the build has --dart-define=STAX_SMS_CAPTURE=true (see
# build.gradle.kts). The SMS receiver is named in the :sms_capture manifest
# and the channel is bound from MainActivity through SmsCaptureBinding.
-keep class in.stax.stax.sms.** { *; }
-keep class in.stax.stax.SmsCaptureBinding { *; }
