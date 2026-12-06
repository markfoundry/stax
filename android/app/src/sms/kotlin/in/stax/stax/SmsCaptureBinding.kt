package `in`.stax.stax

import android.app.Activity
import `in`.stax.stax.sms.SmsCaptureChannel
import io.flutter.plugin.common.BinaryMessenger

/**
 * MainActivity's one hook into SMS capture. This is the real one, compiled
 * only when the build has `--dart-define=STAX_SMS_CAPTURE=true`; a default
 * build compiles the empty twin in src/nosms instead (see build.gradle.kts),
 * so none of the SMS classes exist in it.
 */
class SmsCaptureBinding(activity: Activity) {
    private val channel = SmsCaptureChannel(activity)

    fun register(messenger: BinaryMessenger) {
        channel.register(messenger)
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) =
        channel.onRequestPermissionsResult(requestCode, grantResults)

    fun cancelPending() = channel.cancelPending()
}
