import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:share_plus/share_plus.dart';

import '../data/local/app_database.dart';
import '../utils/app_info.dart';
import 'backup/backup_format.dart';

/// `stax-backup-2026-11-28.json`: dated, so backups saved over time do not
/// overwrite each other.
String backupFileName(DateTime at) {
  String p(int v) => v.toString().padLeft(2, '0');
  return 'stax-backup-${at.year}-${p(at.month)}-${p(at.day)}.json';
}

/// Builds and shares a full JSON backup of everything the user owns, enough
/// to rebuild the app on a fresh install (see [BackupData] for the format
/// and `BackupRestoreService` for the way back in). Backs Settings >
/// Backup & restore > "Back up now".
///
/// Raw SMS text never goes in: the capture queue (pending_captures) is left
/// out entirely, and so are the SMS capture switch and import marker, which
/// belong to the phone rather than to the data.
class BackupService {
  const BackupService();

  /// Reads every backed-up table, ordered by id so two backups of the same
  /// data are identical. No file IO.
  Future<BackupData> collect(AppDatabase db) async {
    Future<List<D>> all<T extends Table, D>(
      TableInfo<T, D> table,
      Expression<Object> Function(T) orderBy,
    ) => (db.select(
      table,
    )..orderBy([(t) => OrderingTerm.asc(orderBy(t))])).get();

    final settings = await db.settingsRepository.getSettingsOrNull();
    return BackupData(
      version: backupVersion,
      categories: await all(db.categories, (t) => t.id),
      accounts: await all(db.accounts, (t) => t.id),
      transactions: await all(db.transactions, (t) => t.id),
      budgets: await all(db.budgets, (t) => t.id),
      recurringRules: await all(db.recurringRules, (t) => t.id),
      tags: await all(db.tags, (t) => t.id),
      transactionTags:
          await (db.select(db.transactionTags)..orderBy([
                (t) => OrderingTerm.asc(t.transactionId),
                (t) => OrderingTerm.asc(t.tagId),
              ]))
              .get(),
      savingsGoals: await all(db.savingsGoals, (t) => t.id),
      settings: settings == null ? null : BackupSettings.fromRow(settings),
      merchantRules: await all(db.merchantRules, (t) => t.merchantKey),
      captureAccountLinks: await all(db.captureAccountLinks, (t) => t.last4),
    );
  }

  /// Pure data assembly, no file IO - directly testable against an
  /// in-memory database.
  Future<Map<String, dynamic>> buildBackup({
    required AppDatabase database,
    DateTime? now,
  }) async {
    final data = await collect(database);
    return data.toJson(
      appVersion: kAppVersion,
      schemaVersion: database.schemaVersion,
      exportedAt: now ?? DateTime.now(),
    );
  }

  /// [buildBackup], pretty-printed to a JSON string.
  Future<String> buildBackupJson({
    required AppDatabase database,
    DateTime? now,
  }) async {
    final backup = await buildBackup(database: database, now: now);
    return const JsonEncoder.withIndent('  ').convert(backup);
  }

  /// Shares [buildBackupJson]'s output via the native share sheet (or the
  /// Web Share API/download on web). Builds the [XFile] straight from bytes
  /// rather than writing a temp file first - works the same way on every
  /// platform share_plus supports, web included, since there's no
  /// filesystem to stage a temp file on there. Platform-channel call - not
  /// unit-tested, exercised manually.
  ///
  /// Returns false when the user closed the share sheet without picking a
  /// destination, so the caller does not count that as a backup.
  Future<bool> shareBackup({required AppDatabase database}) async {
    final now = DateTime.now();
    final json = await buildBackupJson(database: database, now: now);

    final result = await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(json),
            name: backupFileName(now),
            mimeType: 'application/json',
          ),
        ],
        subject: 'Stax backup',
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }
}
