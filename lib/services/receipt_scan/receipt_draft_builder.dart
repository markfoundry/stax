import 'package:path/path.dart' as p;
import 'package:stax/data/local/enums.dart';

import 'parsed_receipt.dart';
import 'receipt_parser.dart';

/// Longest shared text we parse. Any app can share arbitrary text into Stax,
/// and a real payment message is a few hundred characters.
const maxSharedTextLength = 4000;

/// Parses shared plain text directly - no OCR involved.
ParsedReceipt buildDraftFromText(
  String text, {
  required TransactionSource source,
}) {
  final capped = text.length > maxSharedTextLength
      ? text.substring(0, maxSharedTextLength)
      : text;
  return parseReceipt(capped, source: source);
}

/// Parses a shared IMAGE's filename for transaction details - still no OCR.
/// Apps like Google Pay name the shared receipt with the amount and payer in
/// the file name itself (e.g. "300.00 From Manali garge on Google Pay.png"),
/// so the name alone is often enough to prefill. Ones that name it generically
/// (CRED's "screenshot.jpg") just yield nothing, leaving a blank draft with
/// only the image attached for the user to fill in.
ParsedReceipt buildDraftFromImageName(
  String imagePath, {
  required TransactionSource source,
  required String receiptPath,
}) {
  return parseReceipt(
    p.basenameWithoutExtension(imagePath),
    source: source,
    receiptPath: receiptPath,
  );
}
