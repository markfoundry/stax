package `in`.stax.stax.sms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONObject

/**
 * Debug-only adb control for the SMS capture pipeline (absent from release).
 * Calls the same SmsQueue/SmsInbox code the MethodChannel uses, e.g.
 * adb shell am broadcast -n in.stax.stax/.sms.SmsDebugReceiver -a in.stax.stax.debug.SMS_PEEK
 */
class SmsDebugReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        resultData = when (intent.action) {
            "in.stax.stax.debug.SMS_SET_ENABLED" -> {
                SmsQueue.setEnabled(context, intent.getBooleanExtra("on", false))
                "enabled=${SmsQueue.isEnabled(context)}"
            }
            "in.stax.stax.debug.SMS_QUEUE_SIZE" -> "size=${SmsQueue.size(context)}"
            // Non-destructive: only the app acks entries after storing them.
            "in.stax.stax.debug.SMS_PEEK" -> json(SmsQueue.peek(context))
            "in.stax.stax.debug.SMS_READ_INBOX" ->
                json(SmsInbox.read(context, intent.getLongExtra("since", 0L)))
            else -> "unknown action"
        }
    }

    private fun json(items: List<SmsEntry>) = JSONArray(items.map { JSONObject(it.toMap()) }).toString()
}
