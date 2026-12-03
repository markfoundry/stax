import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/services/backup/backup_nudge.dart';
import 'package:stax/services/backup/backup_status.dart';
import 'package:stax/state/backup_providers.dart';

void main() {
  final now = DateTime(2026, 11, 28, 12);
  DateTime ago(int days, [int hours = 0]) =>
      now.subtract(Duration(days: days, hours: hours));

  bool show({
    DateTime? lastBackupAt,
    DateTime? snoozedUntil,
    int txCount = 25,
    DateTime? firstTxAt,
  }) => shouldShowBackupNudge(
    now: now,
    lastBackupAt: lastBackupAt,
    snoozedUntil: snoozedUntil,
    txCount: txCount,
    firstTxAt: firstTxAt ?? ago(40),
  );

  group('never backed up', () {
    test('shows once the oldest transaction is over 7 days old', () {
      expect(show(firstTxAt: ago(7, 1)), isTrue);
      expect(show(firstTxAt: ago(60)), isTrue);
    });

    test('waits for a new user: 7 days or less is too early', () {
      expect(show(firstTxAt: ago(7)), isFalse);
      expect(show(firstTxAt: ago(2)), isFalse);
      expect(show(firstTxAt: now), isFalse);
    });

    test('needs at least 10 transactions', () {
      expect(show(txCount: 10), isTrue);
      expect(show(txCount: 9), isFalse);
      expect(show(txCount: 0), isFalse);
    });

    test('no first date, no card', () {
      expect(
        shouldShowBackupNudge(
          now: now,
          lastBackupAt: null,
          snoozedUntil: null,
          txCount: 50,
          firstTxAt: null,
        ),
        isFalse,
      );
    });
  });

  group('has backed up before', () {
    test('shows when the last backup is over 30 days old', () {
      expect(show(lastBackupAt: ago(30, 1)), isTrue);
      expect(show(lastBackupAt: ago(200)), isTrue);
    });

    test('a recent backup hides it, even for an old data set', () {
      expect(show(lastBackupAt: ago(30), firstTxAt: ago(900)), isFalse);
      expect(show(lastBackupAt: ago(1), firstTxAt: ago(900)), isFalse);
      expect(show(lastBackupAt: now, firstTxAt: ago(900)), isFalse);
    });

    test('a backup dated in the future (clock change) hides it', () {
      expect(show(lastBackupAt: now.add(const Duration(days: 3))), isFalse);
    });

    test('still needs 10 transactions', () {
      expect(show(lastBackupAt: ago(90), txCount: 9), isFalse);
    });
  });

  group('snooze', () {
    test('hides while snoozed, shows again once it ends', () {
      final until = now.add(const Duration(days: 14));
      expect(show(snoozedUntil: until), isFalse);
      expect(show(snoozedUntil: now.add(const Duration(seconds: 1))), isFalse);
      expect(show(snoozedUntil: now), isTrue);
      expect(show(snoozedUntil: ago(1)), isTrue);
    });

    test('snoozes the stale-backup case too', () {
      final until = now.add(const Duration(days: 14));
      expect(show(lastBackupAt: ago(90), snoozedUntil: until), isFalse);
    });

    test('a backup made while snoozed keeps it hidden after the snooze', () {
      expect(
        show(lastBackupAt: ago(2), snoozedUntil: ago(1), firstTxAt: ago(900)),
        isFalse,
      );
    });
  });

  group('BackupStatusStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('starts empty', () async {
      final status = await const BackupStatusStore().load();
      expect(status.lastBackupAt, isNull);
      expect(status.snoozedUntil, isNull);
    });

    test('remembers a backup and a snooze', () async {
      const store = BackupStatusStore();
      await store.recordBackup(DateTime(2026, 11, 20, 8));
      await store.snooze(DateTime(2026, 12, 4, 8));

      final status = await store.load();
      expect(status.lastBackupAt, DateTime(2026, 11, 20, 8));
      expect(status.snoozedUntil, DateTime(2026, 12, 4, 8));
    });

    test('a damaged value reads as never', () async {
      SharedPreferences.setMockInitialValues({
        BackupStatusStore.lastBackupKey: 'yesterday',
      });
      final status = await const BackupStatusStore().load();
      expect(status.lastBackupAt, isNull);
    });
  });

  group('backupStatusProvider', () {
    test('a backup recorded before the first load is not lost', () async {
      SharedPreferences.setMockInitialValues({
        BackupStatusStore.snoozedUntilKey: DateTime(
          2030,
        ).millisecondsSinceEpoch,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container
          .read(backupStatusProvider.notifier)
          .markBackedUp(DateTime(2026, 11, 28));

      final status = container.read(backupStatusProvider).value!;
      expect(status.lastBackupAt, DateTime(2026, 11, 28));
      expect(status.snoozedUntil, DateTime(2030));
      expect(
        (await const BackupStatusStore().load()).lastBackupAt,
        DateTime(2026, 11, 28),
      );
    });

    test('snoozing keeps the last backup and lasts 14 days', () async {
      SharedPreferences.setMockInitialValues({
        BackupStatusStore.lastBackupKey: DateTime(
          2026,
          9,
        ).millisecondsSinceEpoch,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container
          .read(backupStatusProvider.notifier)
          .snoozeNudge(DateTime(2026, 11, 28));

      final status = container.read(backupStatusProvider).value!;
      expect(status.lastBackupAt, DateTime(2026, 9));
      expect(status.snoozedUntil, DateTime(2026, 12, 12));
    });
  });
}
