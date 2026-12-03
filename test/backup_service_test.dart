import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/services/backup/backup_format.dart';
import 'package:stax/services/backup_service.dart';
import 'package:stax/utils/app_info.dart';

import 'backup_test_utils.dart';
import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  test('buildBackup writes the versioned envelope', () async {
    final backup = await const BackupService().buildBackup(
      database: db,
      now: DateTime.utc(2026, 11, 28, 10),
    );

    expect(backup['format'], 'stax-backup');
    expect(backup['version'], 2);
    expect(backup['appVersion'], kAppVersion);
    expect(backup['schemaVersion'], db.schemaVersion);
    expect(backup['exportedAt'], '2026-11-28T10:00:00.000Z');
    expect(backup['data'], isA<Map<String, dynamic>>());
  });

  test('buildBackup includes every table with the right counts', () async {
    await populate(db);

    final backup = await const BackupService().buildBackup(database: db);
    final data = backup['data'] as Map<String, dynamic>;

    expect(data['categories'], hasLength(10)); // 9 seeded + Pets
    expect(data['accounts'], hasLength(5)); // 4 seeded + Old wallet
    expect(data['transactions'], hasLength(4));
    expect(data['tags'], hasLength(2));
    expect(data['transactionTags'], hasLength(3));
    expect(data['budgets'], hasLength(2));
    expect(data['recurringRules'], hasLength(2));
    expect(data['savingsGoals'], hasLength(2));
    expect(data['merchantRules'], hasLength(2));
    expect(data['captureAccountLinks'], hasLength(1));
    expect(data['settings'], isA<Map<String, dynamic>>());
    expect(data.keys, isNot(contains('pendingCaptures')));
  });

  test(
    'rules carry their anchor day and next run, categories their look',
    () async {
      await populate(db);

      final data =
          (await const BackupService().buildBackup(database: db))['data']
              as Map<String, dynamic>;

      final rent = (data['recurringRules'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((r) => r['payee'] == 'Landlord');
      expect(rent['anchorDay'], 31);
      expect(
        DateTime.parse(rent['nextRunAt'] as String).toLocal(),
        DateTime(2026, 12, 31, 9),
      );
      final pets = (data['categories'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((c) => c['name'] == 'Pets');
      expect(pets, containsPair('color', '#8D6E63'));
      expect(pets, containsPair('icon', 'pets'));
      expect(pets, containsPair('archived', true));
    },
  );

  test('buildBackupJson produces valid JSON that parses back', () async {
    await populate(db);

    final json = await const BackupService().buildBackupJson(database: db);

    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded['version'], 2);
    final parsed = BackupData.parse(Uint8List.fromList(utf8.encode(json)));
    expect(parsed.transactions, hasLength(4));
    expect(parsed.version, backupVersion);
    expect(parsed.dateRange!.first, DateTime(2025, 2, 28, 23, 59));
    expect(parsed.dateRange!.last, DateTime(2026, 11, 8, 21, 40));
  });

  test('backup files are named by date', () {
    expect(backupFileName(DateTime(2026, 3, 5)), 'stax-backup-2026-03-05.json');
  });

  test('two backups of the same data are identical', () async {
    await populate(db);
    final at = DateTime.utc(2026, 11, 28);

    final a = await const BackupService().buildBackupJson(
      database: db,
      now: at,
    );
    final b = await const BackupService().buildBackupJson(
      database: db,
      now: at,
    );

    expect(a, b);
  });

  test('a backup of an empty app is refused on restore', () async {
    final json = await const BackupService().buildBackupJson(database: db);

    expect(
      () => BackupData.parse(Uint8List.fromList(utf8.encode(json))),
      throwsA(isA<BackupFormatException>()),
    );
  });
}
