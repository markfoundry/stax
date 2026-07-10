import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies a shared/picked receipt image into the app's own documents
/// folder (mirrors [AppDatabase]'s own use of path_provider) so it survives
/// after the share sheet's or picker's temp/cache file is cleaned up.
Future<String> saveReceiptImage(File source) async {
  final docsDir = await getApplicationDocumentsDirectory();
  final receiptsDir = Directory(p.join(docsDir.path, 'receipts'));
  await receiptsDir.create(recursive: true);

  final ext = p.extension(source.path);
  final fileName = 'receipt_${DateTime.now().microsecondsSinceEpoch}$ext';
  final saved = await source.copy(p.join(receiptsDir.path, fileName));
  return saved.path;
}
