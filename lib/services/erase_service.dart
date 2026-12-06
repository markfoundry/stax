import 'package:flutter/foundation.dart';
import 'package:stax/data/local/app_database.dart';

import 'backup/snapshot_store.dart';
import 'receipt_scan/receipt_store.dart';

/// Everything "Erase all data" removes, in one place so the confirmation
/// dialog, the privacy policy and the code cannot drift apart:
///  - every transaction, budget, recurring rule and capture row, with the
///    categories reset to the defaults ([AppDatabase.eraseAllData]);
///  - the receipt photos folder;
///  - the safety copies folder (the full data as it was before each
///    restore), which would otherwise keep the erased history on the phone.
///
/// The rows go first, before either folder is even opened, so nothing about
/// the file side can stop the database from being erased. Each folder is
/// then opened and removed on its own, so one failing does not keep the
/// other. Returns false when a folder could not be removed, so the caller
/// can say so instead of claiming a clean wipe. An opener that returns null
/// (web: no filesystem) has nothing to remove.
Future<bool> eraseEverything({
  required AppDatabase db,
  required Future<ReceiptStore?> Function() openReceipts,
  required Future<SnapshotStore?> Function() openSnapshots,
}) async {
  await db.eraseAllData();
  var filesErased = true;
  try {
    await (await openReceipts())?.deleteAll();
  } catch (e) {
    debugPrint('eraseEverything: receipts failed (${e.runtimeType})');
    filesErased = false;
  }
  try {
    await (await openSnapshots())?.deleteAll();
  } catch (e) {
    debugPrint('eraseEverything: safety copies failed (${e.runtimeType})');
    filesErased = false;
  }
  return filesErased;
}
