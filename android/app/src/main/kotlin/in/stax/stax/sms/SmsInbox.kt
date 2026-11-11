package `in`.stax.stax.sms

import android.content.Context
import android.provider.Telephony

/** One-time history import: inbox SMS since [sinceMs] that pass [SmsFilter]. Needs READ_SMS. */
object SmsInbox {
    fun read(ctx: Context, sinceMs: Long): List<SmsEntry> {
        val out = mutableListOf<SmsEntry>()
        ctx.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(
                Telephony.Sms.ADDRESS,
                Telephony.Sms.BODY,
                Telephony.Sms.DATE,
                Telephony.Sms.DATE_SENT,
            ),
            "${Telephony.Sms.DATE} >= ?",
            arrayOf(sinceMs.toString()),
            "${Telephony.Sms.DATE} ASC",
        )?.use { c ->
            while (c.moveToNext()) {
                val sender = c.getString(0)
                val body = c.getString(1)
                if (!SmsFilter.accepts(sender, body)) continue
                // date_sent matches the live receiver's SmsMessage.timestampMillis.
                val sent = c.getLong(3)
                out += SmsEntry(sender, body.take(SmsQueue.MAX_BODY), if (sent > 0) sent else c.getLong(2))
            }
        }
        return out
    }
}
