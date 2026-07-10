import 'package:stax/data/local/enums.dart';

import 'parsed_receipt.dart';
import 'receipt_parser.dart';

/// Parses shared plain text directly - no OCR involved.
ParsedReceipt buildDraftFromText(
  String text, {
  required TransactionSource source,
}) {
  return parseReceipt(text, source: source);
}
