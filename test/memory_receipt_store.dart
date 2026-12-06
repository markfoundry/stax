import 'package:stax/services/receipt_scan/receipt_store.dart';

/// In-memory [ReceiptStore] for tests: a fake receipts folder at [root].
/// [files] maps a stored path to the source path it was copied from.
class MemoryReceiptStore implements ReceiptStore {
  static const root = '/app/receipts';

  final files = <String, String>{};

  /// Set to make [save] fail, like a full disk or a vanished source file.
  bool failSaves = false;

  /// Puts a file straight into the fake folder; returns its path.
  String put(String name) {
    files['$root/$name'] = 'seeded';
    return '$root/$name';
  }

  @override
  bool owns(String path) => path.startsWith('$root/');

  @override
  Future<String> save(String sourcePath) async {
    if (failSaves) throw StateError('disk full');
    final path = '$root/receipt_${files.length}.jpg';
    files[path] = sourcePath;
    return path;
  }

  @override
  Future<void> delete(String path) async {
    if (owns(path)) files.remove(path);
  }

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<void> deleteAll() async => files.clear();
}
