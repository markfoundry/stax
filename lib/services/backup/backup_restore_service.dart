import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;

import '../../data/local/app_database.dart';
import '../backup_service.dart';
import 'backup_format.dart';
import 'snapshot_store.dart';

/// A restore that did not happen. [message] is plain language for the user;
/// nothing on the phone was changed.
class BackupRestoreException implements Exception {
  const BackupRestoreException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Replaces everything on this phone with a validated [BackupData].
///
/// Parse and validate first ([BackupData.parse]), confirm with the user,
/// then call [restore]. The swap runs in one database transaction, so any
/// failure leaves the data exactly as it was.
class BackupRestoreService {
  const BackupRestoreService();

  /// Writes the current data to [snapshots] (when given) before touching
  /// anything, then swaps in [backup]. The two newest snapshots are kept.
  /// Skipped without a [snapshots] store, which only happens on web.
  Future<void> restore({
    required AppDatabase database,
    required BackupData backup,
    SnapshotStore? snapshots,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    if (snapshots != null) {
      try {
        final current = await const BackupService().buildBackupJson(
          database: database,
          now: at,
        );
        await snapshots.write(snapshotName(at), current);
        await pruneSnapshots(snapshots);
      } catch (e) {
        debugPrint(
          'BackupRestoreService.restore: safety copy failed (${e.runtimeType})',
        );
        throw const BackupRestoreException(
          'Could not save a safety copy of your current data, so nothing was changed.',
        );
      }
    }

    try {
      await database.transaction(() => _replace(database, backup));
    } catch (e) {
      debugPrint(
        'BackupRestoreService.restore: rolled back (${e.runtimeType})',
      );
      throw const BackupRestoreException(
        'The restore did not finish, so nothing on this phone was changed.',
      );
    }
  }

  /// Delete order follows the foreign keys (children first), insert order is
  /// the reverse. Sections the file does not carry (v1 has no tags, goals,
  /// settings or merchant rules) are left as they are.
  ///
  /// Rows keep their backed-up ids. SQLite's AUTOINCREMENT counter moves up
  /// to the highest id inserted and never back down, so new rows always get
  /// ids above everything restored.
  Future<void> _replace(AppDatabase db, BackupData b) async {
    // The capture queue is device-local, holds raw SMS text and points at
    // the transactions being replaced, so it is cleared, never restored.
    await db.delete(db.pendingCaptures).go();
    if (b.captureAccountLinks != null) {
      await db.delete(db.captureAccountLinks).go();
    }
    if (b.merchantRules != null) await db.delete(db.merchantRules).go();
    await db.delete(db.transactionTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.recurringRules).go();
    await db.delete(db.budgets).go();
    if (b.tags != null) await db.delete(db.tags).go();
    if (b.savingsGoals != null) await db.delete(db.savingsGoals).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();

    await db.batch((batch) {
      batch.insertAll(db.categories, b.categories);
      batch.insertAll(db.accounts, b.accounts);
      batch.insertAll(db.recurringRules, b.recurringRules);
      batch.insertAll(db.transactions, b.transactions);
      batch.insertAll(db.budgets, b.budgets);
      if (b.tags != null) batch.insertAll(db.tags, b.tags!);
      if (b.transactionTags != null) {
        batch.insertAll(db.transactionTags, b.transactionTags!);
      }
      if (b.savingsGoals != null) {
        batch.insertAll(db.savingsGoals, b.savingsGoals!);
      }
      if (b.merchantRules != null) {
        batch.insertAll(db.merchantRules, b.merchantRules!);
      }
      if (b.captureAccountLinks != null) {
        batch.insertAll(db.captureAccountLinks, b.captureAccountLinks!);
      }
    });

    final s = b.settings;
    if (s != null) {
      await db.settingsRepository.ensureDefaultRow();
      await db.settingsRepository.updateSettings(
        SettingsCompanion(
          displayName: Value(s.displayName),
          currencyCode: Value(s.currencyCode),
          monthStartDay: Value(s.monthStartDay),
          themeMode: Value(s.themeMode),
          budgetAlertsEnabled: Value(s.budgetAlertsEnabled),
          billRemindersEnabled: Value(s.billRemindersEnabled),
          billReminderLeadDays: Value(s.billReminderLeadDays),
          calculatorPad: Value(s.calculatorPad),
        ),
      );
    }
  }
}
