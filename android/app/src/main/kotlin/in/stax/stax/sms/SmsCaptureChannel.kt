package `in`.stax.stax.sms

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.net.Uri
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** MethodChannel 'in.stax.stax/sms_capture'; see lib/services/capture_native/sms_capture_channel.dart. */
class SmsCaptureChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private var pending: Pair<Int, MethodChannel.Result>? = null
    private val ctx get() = activity.applicationContext

    fun register(messenger: BinaryMessenger) =
        MethodChannel(messenger, NAME).setMethodCallHandler(this)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setEnabled" -> {
                val on = call.arguments as? Boolean
                    ?: return result.error("BAD_ARGS", "setEnabled expects a bool", null)
                SmsQueue.setEnabled(ctx, on)
                if (!on) SmsCaptureNotifier.cancel(ctx)
                result.success(null)
            }
            "isEnabled" -> result.success(SmsQueue.isEnabled(ctx))
            "hasReceivePermission" -> result.success(granted(Manifest.permission.RECEIVE_SMS))
            "requestReceivePermission" -> request(Manifest.permission.RECEIVE_SMS, REQ_RECEIVE, result)
            "hasReadPermission" -> result.success(granted(Manifest.permission.READ_SMS))
            "requestReadPermission" -> request(Manifest.permission.READ_SMS, REQ_READ, result)
            "peekQueue" -> result.success(SmsQueue.peek(ctx).map { it.toMap() })
            "ackQueue" -> {
                val acked = (call.arguments as? List<*>)?.mapNotNull { entry(it) }
                    ?: return result.error("BAD_ARGS", "ackQueue expects a list", null)
                SmsQueue.ack(ctx, acked)
                SmsCaptureNotifier.cancel(ctx)
                result.success(null)
            }
            "queueSize" -> result.success(SmsQueue.size(ctx))
            "readInbox" -> readInbox(call.arguments, result)
            "openAppSettings" -> try {
                activity.startActivity(
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", ctx.packageName, null),
                    ),
                )
                result.success(null)
            } catch (e: ActivityNotFoundException) {
                result.error("NO_SETTINGS", "App info is unavailable", null)
            }
            else -> result.notImplemented()
        }
    }

    private fun entry(raw: Any?): SmsEntry? {
        val m = raw as? Map<*, *> ?: return null
        return SmsEntry(
            m["sender"] as? String ?: return null,
            m["body"] as? String ?: return null,
            (m["receivedAtMs"] as? Number)?.toLong() ?: return null,
        )
    }

    /** Forwarded from MainActivity.onRequestPermissionsResult. */
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        val (code, result) = pending ?: return
        if (code != requestCode) return
        pending = null
        result.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    /** The activity is going away mid-dialog: never leave Dart awaiting. */
    fun cancelPending() {
        pending?.second?.error("CANCELLED", "Permission dialog closed", null)
        pending = null
    }

    private fun granted(permission: String) =
        ctx.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun request(permission: String, code: Int, result: MethodChannel.Result) {
        if (granted(permission)) return result.success(true)
        if (pending != null) return result.error("BUSY", "A permission request is showing", null)
        pending = code to result
        activity.requestPermissions(arrayOf(permission), code)
    }

    private fun readInbox(arg: Any?, result: MethodChannel.Result) {
        val since = (arg as? Number)?.toLong()
            ?: return result.error("BAD_ARGS", "readInbox expects sinceMs", null)
        if (!granted(Manifest.permission.READ_SMS)) {
            return result.error("NO_PERMISSION", "READ_SMS not granted", null)
        }
        val main = Handler(Looper.getMainLooper())
        Thread {
            val items = try {
                SmsInbox.read(ctx, since).map { it.toMap() }
            } catch (e: Exception) {
                null
            }
            main.post {
                if (items == null) result.error("READ_FAILED", "Could not read the inbox", null)
                else result.success(items)
            }
        }.start()
    }

    private companion object {
        const val NAME = "in.stax.stax/sms_capture"
        const val REQ_RECEIVE = 7311
        const val REQ_READ = 7312
    }
}
