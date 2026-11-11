package `in`.stax.stax.sms

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Telephony
import android.util.Log
import `in`.stax.stax.MainActivity
import `in`.stax.stax.R

/**
 * Manifest receiver for SMS_RECEIVED. Inert unless the user opted in; it only
 * filters and queues, Dart drains and parses on the next app open.
 */
class SmsCaptureReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val entries = try {
            if (!SmsQueue.isEnabled(context)) return
            collect(intent)
        } catch (e: Exception) {
            Log.w(TAG, "onReceive: dropped broadcast (${e.javaClass.simpleName})")
            return
        }
        if (entries.isEmpty()) return
        // The queue rewrite can be large; keep it off the main thread.
        val done = goAsync()
        Thread {
            try {
                SmsCaptureNotifier.post(context, SmsQueue.enqueue(context, entries))
            } catch (e: Exception) {
                Log.w(TAG, "onReceive: dropped broadcast (${e.javaClass.simpleName})")
            } finally {
                done.finish()
            }
        }.start()
    }

    private fun collect(intent: Intent): List<SmsEntry> {
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return emptyList()
        // A long SMS arrives as several parts; join them per sender like the inbox does.
        return parts.filterNotNull()
            .groupBy { it.originatingAddress.orEmpty() }
            .map { (sender, msgs) ->
                val at = msgs.first().timestampMillis
                SmsEntry(
                    sender,
                    msgs.joinToString("") { it.messageBody.orEmpty() }.take(SmsQueue.MAX_BODY),
                    if (at > 0) at else System.currentTimeMillis(),
                )
            }
            .filter { SmsFilter.accepts(it.sender, it.body) }
    }

    private companion object {
        const val TAG = "SmsCaptureReceiver"
    }
}

/** Generic "N new transactions to review" notification; never shows amounts. */
object SmsCaptureNotifier {
    private const val CHANNEL_ID = "sms_capture"
    private const val NOTIFICATION_ID = 7301

    fun post(ctx: Context, count: Int) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Captured transactions",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
            Notification.Builder(ctx, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(ctx)
        }
        val open = PendingIntent.getActivity(
            ctx,
            0,
            // home_widget's launch action forwards the data URI to Dart.
            Intent(ctx, MainActivity::class.java)
                .setAction("es.antonborri.home_widget.action.LAUNCH")
                .setData(Uri.parse("stax://pending"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val text = if (count == 1) "1 new transaction to review"
        else "$count new transactions to review"
        nm.notify(
            NOTIFICATION_ID,
            builder.setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("Stax")
                .setContentText(text)
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }

    fun cancel(ctx: Context) {
        ctx.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
    }
}
