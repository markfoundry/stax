package `in`.stax.stax.sms

import org.junit.Assert.assertEquals
import org.junit.Test

class SmsQueueTest {
    private fun e(body: String, at: Long = 1_000L) = SmsEntry("AX-HDFCBK", body, at)

    @Test
    fun mergeDropsTheSameSmsInTheSameSecond() {
        val merged = SmsQueue.merged(listOf(e("Rs 1", 1_000)), listOf(e("Rs 1", 1_900), e("Rs 1", 2_000)))
        assertEquals(listOf(e("Rs 1", 1_000), e("Rs 1", 2_000)), merged)
    }

    @Test
    fun mergeKeepsTheNewestCap() {
        val merged = SmsQueue.merged(List(SmsQueue.CAP) { e("Rs $it") }, listOf(e("new")))
        assertEquals(SmsQueue.CAP, merged.size)
        assertEquals(e("new"), merged.last())
        assertEquals(e("Rs 1"), merged.first())
    }

    @Test
    fun ackRemovesOnlyPeekedEntries() {
        val peeked = listOf(e("a"), e("b"))
        // "c" arrived between peek and ack and must survive.
        assertEquals(listOf(e("c")), SmsQueue.remaining(peeked + e("c"), peeked))
        assertEquals(peeked, SmsQueue.remaining(peeked, emptyList()))
    }
}
