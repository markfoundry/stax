import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'receipt_store.dart';

/// Image files in one directory.
class DirectoryReceiptStore implements ReceiptStore {
  DirectoryReceiptStore(this.directory);

  final Directory directory;

  @override
  bool owns(String path) => p.isWithin(directory.path, path);

  @override
  Future<String> save(String sourcePath) async {
    await directory.create(recursive: true);
    final ext = p.extension(sourcePath);
    var name = 'receipt_${DateTime.now().microsecondsSinceEpoch}$ext';
    // Two saves in the same microsecond must not share a file.
    for (var n = 1; await File(p.join(directory.path, name)).exists(); n++) {
      name = 'receipt_${DateTime.now().microsecondsSinceEpoch}_$n$ext';
    }
    final saved = await File(sourcePath).copy(p.join(directory.path, name));
    return saved.path;
  }

  @override
  Future<void> delete(String path) async {
    if (!owns(path)) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<List<String>> list() async {
    if (!await directory.exists()) return const [];
    return [
      await for (final entry in directory.list())
        if (entry is File) entry.path,
    ];
  }

  @override
  Future<void> deleteAll() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}

/// `receipts/` in the app-private documents directory, next to the database.
Future<ReceiptStore?> openAppReceiptStore() async {
  final docs = await getApplicationDocumentsDirectory();
  return DirectoryReceiptStore(Directory(p.join(docs.path, 'receipts')));
}
