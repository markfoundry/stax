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
 * Opt-in flag plus the app-private FIFO of SMS waiting for Dart to drain.
 * Raw text lives here only until drained; disabling capture wipes it.
 */
object SmsQueue {
    const val CAP = 500
    private const val FILE_NAME = "sms_capture_queue.json"
    private const val PREFS = "stax_sms_capture"
    private const val KEY_ENABLED = "enabled"

    fun isEnabled(ctx: Context): Boolean = prefs(ctx).getBoolean(KEY_ENABLED, false)

    @Synchronized
    fun setEnabled(ctx: Context, on: Boolean) {
        prefs(ctx).edit().putBoolean(KEY_ENABLED, on).commit()
        if (!on) file(ctx).delete()
    }

    /** Appends, keeps the newest [CAP], returns the new size. */
    @Synchronized
    fun enqueue(ctx: Context, items: List<SmsEntry>): Int {
        val all = (read(ctx) + items).takeLast(CAP)
        write(ctx, all)
        return all.size
    }

    @Synchronized
    fun drain(ctx: Context): List<SmsEntry> {
        val all = read(ctx)
        file(ctx).delete()
        return all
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
        val arr = JSONArray()
        items.forEach {
            arr.put(
                JSONObject().put("sender", it.sender).put("body", it.body)
                    .put("receivedAtMs", it.receivedAtMs),
            )
        }
        val f = file(ctx)
        val out = f.startWrite()
        try {
            out.write(arr.toString().toByteArray(Charsets.UTF_8))
            f.finishWrite(out)
        } catch (e: Exception) {
            f.failWrite(out)
            throw e
        }
    }
}
