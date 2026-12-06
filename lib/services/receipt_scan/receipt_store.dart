import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:stax/data/local/app_database.dart';

import 'receipt_store_stub.dart'
    if (dart.library.io) 'receipt_store_io.dart'
    as platform;

/// Where the receipt images attached to transactions live: one app-private
/// folder. A small seam so the keep/delete rules below are testable without
/// a real directory (see snapshot_store.dart for the same idea).
abstract class ReceiptStore {
  /// Whether [path] is a file inside this store.
  bool owns(String path);

  /// Copies the image at [sourcePath] in and returns the copy's path.
  Future<String> save(String sourcePath);

  /// Deletes [path] if this store [owns] it; anything else is left alone.
  Future<void> delete(String path);

  /// The path of every stored image.
  Future<List<String>> list();

  /// Removes every stored image and the folder itself.
  Future<void> deleteAll();
}

/// The app-private store, or null on platforms without a filesystem (web).
Future<ReceiptStore?> openAppReceiptStore() => platform.openAppReceiptStore();

/// Keeps the image a new transaction is being saved with: copies
/// [sourcePath] into [store] and returns the stored path, or returns it
/// unchanged when it is already there. Null (the entry is saved without an
/// image) when there is no store or the copy fails: a missing picture must
/// never block saving the money.
///
/// This is the only place an image is copied. It used to happen the moment
/// something was shared into the app, so every cancelled share left a file
/// behind for good.
Future<String?> keepReceipt(ReceiptStore? store, String sourcePath) async {
  if (store == null) return null;
  if (store.owns(sourcePath)) return sourcePath;
  try {
    return await store.save(sourcePath);
  } catch (e) {
    debugPrint('keepReceipt: copy failed (${e.runtimeType})');
    return null;
  }
}

/// Deletes the stored image at [path] unless a transaction still points at
/// it. Called after a transaction is deleted for good.
Future<void> deleteReceiptIfUnused(
  ReceiptStore? store,
  AppDatabase db,
  String? path,
) async {
  if (store == null || path == null || !store.owns(path)) return;
  try {
    final users = await (db.select(
      db.transactions,
    )..where((t) => t.receiptPath.equals(path))).get();
    if (users.isEmpty) await store.delete(path);
  } catch (e) {
    debugPrint('deleteReceiptIfUnused: failed (${e.runtimeType})');
  }
}

/// What [sweepReceipts] did.
typedef ReceiptSweep = ({int filesDeleted, int pathsCleared});

/// Start-up tidy, both ways:
///  - a stored image no transaction points at is deleted (an entry deleted
///    by an older build, a restore that replaced the rows);
///  - a transaction pointing at an image that is not in the store has the
///    path cleared (a backup restored on another phone, where the old
///    phone's file never existed).
///
/// The files are listed before the rows are read, so an image saved while
/// this runs is never in the list and cannot be taken for an orphan.
Future<ReceiptSweep> sweepReceipts(ReceiptStore store, AppDatabase db) async {
  final files = (await store.list()).toSet();
  final rows = await (db.select(
    db.transactions,
  )..where((t) => t.receiptPath.isNotNull())).get();
  final referenced = {for (final row in rows) row.receiptPath!};

  var filesDeleted = 0;
  for (final file in files.difference(referenced)) {
    await store.delete(file);
    filesDeleted++;
  }

  final dangling = referenced.difference(files);
  var pathsCleared = 0;
  if (dangling.isNotEmpty) {
    // Raw SQL so updated_at is left alone: nothing the user did changed.
    for (final path in dangling) {
      pathsCleared += await db.customUpdate(
        'UPDATE transactions SET receipt_path = NULL WHERE receipt_path = ?',
        variables: [Variable.withString(path)],
        updates: {db.transactions},
      );
    }
  }
  return (filesDeleted: filesDeleted, pathsCleared: pathsCleared);
}
