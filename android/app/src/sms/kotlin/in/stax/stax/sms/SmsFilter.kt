package `in`.stax.stax.sms

/** Pure checks shared by the live receiver and the inbox import. */
object SmsFilter {
    // Bank/service sender IDs such as AX-HDFCBK or VM-SBIUPI-S.
    private val senderShape = Regex("^[A-Za-z0-9-]{3,20}$")
    // Rs/INR/rupee sign next to a number, either order (Rs.499, INR 1,000, 250 INR), or the
    // bare "debited by 250" some banks send. Keep in step with the Dart parser's amount anchor.
    private val rupeeAmount = Regex(
        "(?:\\brs\\.?|\\binr|\u20B9)\\s*\\d|\\d\\s*(?:inr|rs)\\b|\\b(?:debited|credited)\\s+by\\s*\\d",
        RegexOption.IGNORE_CASE,
    )

    /** True for alphanumeric sender IDs; never for phone numbers or short codes. */
    fun isAlphanumericSender(sender: String?): Boolean {
        val s = sender?.trim() ?: return false
        return senderShape.matches(s) && s.any { it.isLetter() }
    }

    fun hasRupeeAmount(body: String?): Boolean =
        body != null && rupeeAmount.containsMatchIn(body)

    fun accepts(sender: String?, body: String?): Boolean =
        isAlphanumericSender(sender) && hasRupeeAmount(body)
}
