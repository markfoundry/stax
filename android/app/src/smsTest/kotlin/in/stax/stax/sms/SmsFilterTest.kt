package `in`.stax.stax.sms

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SmsFilterTest {
    @Test
    fun keepsOnlyAlphanumericSenderIds() {
        listOf("AX-HDFCBK", "VM-SBIUPI-S", "JD-ICICIT", "HDFCBK").forEach {
            assertTrue(it, SmsFilter.isAlphanumericSender(it))
        }
        listOf(null, "", "AB", "9876543210", "+919876543210", "57575", "John Doe").forEach {
            assertFalse("$it", SmsFilter.isAlphanumericSender(it))
        }
    }

    @Test
    fun needsARupeeAmount() {
        listOf(
            "Rs 499.00 debited", "Rs.499 spent", "INR 1,250.00 debited",
            "₹500 paid to SWIGGY", "credited with 250 INR", "paid 25rs",
        ).forEach { assertTrue(it, SmsFilter.hasRupeeAmount(it)) }
        listOf(null, "Your OTP is 4455", "Mrs 5 call", "5 hrs left", "USD 20 spent")
            .forEach { assertFalse("$it", SmsFilter.hasRupeeAmount(it)) }
    }

    @Test
    fun acceptsTheBareDebitedByForm() {
        listOf("A/c XX1234 debited by 250.00 on 05Nov", "A/c XX1234 credited by 1,000", "Debited by250")
            .forEach { assertTrue(it, SmsFilter.hasRupeeAmount(it)) }
        listOf("debited by cheque", "credited by the bank", "debited by mistake 5")
            .forEach { assertFalse(it, SmsFilter.hasRupeeAmount(it)) }
    }

    @Test
    fun acceptsNeedsBoth() {
        assertTrue(SmsFilter.accepts("AX-HDFCBK", "Rs 10 debited"))
        assertFalse(SmsFilter.accepts("9876543210", "Rs 10 debited"))
        assertFalse(SmsFilter.accepts("AX-HDFCBK", "Your OTP is 4455"))
    }
}
