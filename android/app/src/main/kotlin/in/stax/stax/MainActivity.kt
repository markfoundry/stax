package `in`.stax.stax

import `in`.stax.stax.sms.SmsCaptureChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var smsCapture: SmsCaptureChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        smsCapture = SmsCaptureChannel(this).also {
            it.register(flutterEngine.dartExecutor.binaryMessenger)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        // super keeps plugin permission flows (POST_NOTIFICATIONS) working.
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        smsCapture?.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        smsCapture?.cancelPending()
        super.onDestroy()
    }
}
