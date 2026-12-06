import 'dart:typed_data';

import 'package:drift/drift.dart' show BaseAggregate;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/app_database.dart';
import '../services/backup/backup_nudge.dart';
import '../services/backup/backup_status.dart';
import '../services/backup/snapshot_store.dart';
import '../services/backup_service.dart';
import '../services/receipt_scan/receipt_store.dart';
import 'database_providers.dart';

/// Opens the system file picker for a backup (.json). Replaceable in tests,
/// since the real picker is a platform channel.
class BackupFilePicker {
  const BackupFilePicker();

  /// The picked file's bytes, or null if the user cancels. Same
  /// `withData: true` approach as the CSV import, so it works on web too.
  Future<Uint8List?> pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    return result?.files.single.bytes;
  }
}

final backupFilePickerProvider = Provider<BackupFilePicker>(
  (ref) => const BackupFilePicker(),
);

/// Opens the share sheet with a fresh backup; true unless the user closed it
/// without choosing. Replaceable in tests (it is a platform channel).
final backupSharerProvider = Provider<Future<bool> Function(AppDatabase)>(
  (ref) =>
      (database) => const BackupService().shareBackup(database: database),
);

/// Where the pre-restore safety copy goes; null on web (no filesystem).
final snapshotStoreProvider = Provider<Future<SnapshotStore?> Function()>(
  (ref) => openAppSnapshotStore,
);

/// Where receipt images are kept; null on web. Replaceable in tests (the
/// real one asks path_provider, a platform channel).
final receiptStoreProvider = Provider<Future<ReceiptStore?> Function()>(
  (ref) => openAppReceiptStore,
);

/// Last backup time and nudge snooze. Written only by a JSON backup the
/// user actually shared; a CSV export does not count.
class BackupStatusNotifier extends AsyncNotifier<BackupStatus> {
  static const _store = BackupStatusStore();

  @override
  Future<BackupStatus> build() => _store.load();

  /// Records a finished backup, which also hides the nudge card.
  Future<void> markBackedUp([DateTime? now]) async {
    final at = now ?? DateTime.now();
    final current = await future;
    state = AsyncData(
      BackupStatus(lastBackupAt: at, snoozedUntil: current.snoozedUntil),
    );
    await _store.recordBackup(at);
  }

  /// "Not now": hides the nudge for [backupNudgeSnooze].
  Future<void> snoozeNudge([DateTime? now]) async {
    final until = (now ?? DateTime.now()).add(backupNudgeSnooze);
    final current = await future;
    state = AsyncData(
      BackupStatus(lastBackupAt: current.lastBackupAt, snoozedUntil: until),
    );
    await _store.snooze(until);
  }
}

final backupStatusProvider =
    AsyncNotifierProvider<BackupStatusNotifier, BackupStatus>(
      BackupStatusNotifier.new,
    );

/// How many transactions there are and when the oldest happened, in one
/// aggregate query (the nudge must not load every row to count them).
typedef TransactionStats = ({int count, DateTime? firstAt});

final transactionStatsProvider = StreamProvider<TransactionStats>((ref) {
  final db = ref.watch(databaseProvider);
  final count = db.transactions.id.count();
  final first = db.transactions.occurredAt.min();
  final query = db.selectOnly(db.transactions)..addColumns([count, first]);
  return query.watchSingle().map(
    (row) => (count: row.read(count) ?? 0, firstAt: row.read(first)),
  );
});
