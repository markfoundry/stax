package `in`.stax.stax.sms

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** One filtered SMS as it crosses the channel (keys match the Dart contract). */
data class SmsEntry(val sender: String, val body: String, val receivedAtMs: Long) {
    fun toMap(): Map<String, Any> =
        mapOf("sender" to sender, "body" to body, "receivedAtMs" to receivedAtMs)
}

/**
 * Opt-in flag plus the app-private FIFO of SMS waiting for Dart. Dart peeks,
 * stores the parsed fields, then acks; raw text lives here only until acked
 * and disabling capture wipes it.
 */
object SmsQueue {
    const val CAP = 500
    const val MAX_BODY = 1000
    private const val FILE_NAME = "sms_capture_queue.json"
    private const val PREFS = "stax_sms_capture"
    private const val KEY_ENABLED = "enabled"

    fun isEnabled(ctx: Context): Boolean = prefs(ctx).getBoolean(KEY_ENABLED, false)

    @Synchronized
    fun setEnabled(ctx: Context, on: Boolean) {
        prefs(ctx).edit().putBoolean(KEY_ENABLED, on).commit()
        if (!on) file(ctx).delete()
    }

    /** Appends, drops exact repeats, keeps the newest [CAP], returns the new size. */
    @Synchronized
    fun enqueue(ctx: Context, items: List<SmsEntry>): Int {
        val all = merged(read(ctx), items)
        write(ctx, all)
        return all.size
    }

    /** Every queued entry; removes nothing. */
    @Synchronized
    fun peek(ctx: Context): List<SmsEntry> = read(ctx)

    /** Removes [acked] (entries from [peek]); anything queued since stays. */
    @Synchronized
    fun ack(ctx: Context, acked: List<SmsEntry>) {
        val left = remaining(read(ctx), acked)
        if (left.isEmpty()) file(ctx).delete() else write(ctx, left)
    }

    /** Same sender and body in the same second is one SMS seen twice. */
    fun merged(queue: List<SmsEntry>, items: List<SmsEntry>): List<SmsEntry> =
        (queue + items).distinctBy { Triple(it.sender, it.body, it.receivedAtMs / 1000) }
            .takeLast(CAP)

    fun remaining(queue: List<SmsEntry>, acked: List<SmsEntry>): List<SmsEntry> {
        val done = acked.toSet()
        return queue.filterNot { it in done }
    }

    @Synchronized
    fun size(ctx: Context): Int = read(ctx).size

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun file(ctx: Context) = AtomicFile(File(ctx.filesDir, FILE_NAME))

    // A missing or corrupt file reads as empty so one bad write never blocks capture.
    private fun read(ctx: Context): List<SmsEntry> = try {
        val arr = JSONArray(String(file(ctx).readFully(), Charsets.UTF_8))
        (0 until arr.length()).map { i ->
            val o = arr.getJSONObject(i)
            SmsEntry(o.getString("sender"), o.getString("body"), o.getLong("receivedAtMs"))
        }
    } catch (e: Exception) {
        emptyList()
    }

    private fun write(ctx: Context, items: List<SmsEntry>) {
        val json = JSONArray(items.map { JSONObject(it.toMap()) }).toString()
        val f = file(ctx)
        val out = f.startWrite()
        try {
            out.write(json.toByteArray(Charsets.UTF_8))
            f.finishWrite(out)
        } catch (e: Exception) {
            f.failWrite(out)
            throw e
        }
    }
}
