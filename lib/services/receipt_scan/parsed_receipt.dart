import 'package:stax/data/local/enums.dart';

/// Best-effort fields pulled from a receipt image (via OCR) or shared
/// payment text, used to prefill the Add screen. Every field but [type] and
/// [source] is nullable - parsing is a heuristic, and the user always
/// confirms (or corrects) before saving.
class ParsedReceipt {
  final int? amountPaise;

  /// Detected currency, e.g. `'INR'`, `'USD'` - null if no currency marker
  /// was found in the text at all. The app itself is INR-only (no
  /// conversion happens anywhere), so a non-null non-INR code is a signal
  /// to the UI to flag the amount for a manual check rather than trust it.
  final String? currencyCode;
  final DateTime? occurredAt;
  final String? payee;
  final TransactionType type;

  /// A keyword (e.g. `'food'`, `'transport'`) meant to be matched against
  /// real category names the same way [categoryVisual] does - see
  /// [resolveCategoryId].
  final String? categoryGuess;
  final TransactionSource source;
  final String? receiptPath;

  const ParsedReceipt({
    this.amountPaise,
    this.currencyCode,
    this.occurredAt,
    this.payee,
    this.type = TransactionType.expense,
    this.categoryGuess,
    required this.source,
    this.receiptPath,
  });
}
