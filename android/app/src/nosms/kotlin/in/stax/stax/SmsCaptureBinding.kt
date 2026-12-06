package `in`.stax.stax

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger

/**
 * MainActivity's one hook into SMS capture, for a build without it (the
 * default, and the one uploaded to Play): it does nothing and registers no
 * channel. The real one is in src/sms and is compiled instead only with
 * `--dart-define=STAX_SMS_CAPTURE=true` (see build.gradle.kts).
 */
@Suppress("UNUSED_PARAMETER")
class SmsCaptureBinding(activity: Activity) {
    fun register(messenger: BinaryMessenger) = Unit

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) = Unit

    fun cancelPending() = Unit
}
