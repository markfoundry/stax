import 'dart:io';

import 'package:stax/data/local/enums.dart';

import 'ocr_service.dart';
import 'parsed_receipt.dart';
import 'receipt_image_store.dart';
import 'receipt_parser.dart';

/// OCRs the image at [imagePath], parses the recognized text, and saves a
/// copy of the image into app storage for [ParsedReceipt.receiptPath].
/// Shared by the share-intent flow and the Add screen's own "Scan receipt"
/// button so both go through the exact same OCR -> parse -> prefill path.
Future<ParsedReceipt> buildDraftFromImage(
  String imagePath, {
  required OcrService ocr,
  required TransactionSource source,
}) async {
  final text = await ocr.recognizeText(imagePath);
  final receiptPath = await saveReceiptImage(File(imagePath));
  return parseReceipt(text, source: source, receiptPath: receiptPath);
}

/// Parses shared plain text directly - no OCR involved.
ParsedReceipt buildDraftFromText(
  String text, {
  required TransactionSource source,
}) {
  return parseReceipt(text, source: source);
}
