package `in`.stax.stax

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    // Empty in a default build, the real channel only with the SMS define:
    // see SmsCaptureBinding in src/nosms and src/sms.
    private var smsCapture: SmsCaptureBinding? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        smsCapture = SmsCaptureBinding(this).also {
            it.register(flutterEngine.dartExecutor.binaryMessenger)
        }
    }

    // After a low-memory kill the task is restored with its old (launcher)
    // intent and a notification or widget tap arrives here before Dart
    // listens; keep it so initiallyLaunchedFromHomeWidget reads the new URI.
    override fun onNewIntent(intent: Intent) {
        setIntent(intent)
        super.onNewIntent(intent)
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
