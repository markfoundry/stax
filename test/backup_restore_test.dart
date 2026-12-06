import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup/backup_format.dart';
import 'package:stax/services/backup/backup_restore_service.dart';
import 'package:stax/services/backup/snapshot_store.dart';
import 'package:stax/services/backup/snapshot_store_io.dart';

import 'backup_test_utils.dart';
import 'memory_snapshot_store.dart';
import 'test_utils.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase source;
  late AppDatabase target;

  setUp(() async {
    source = openTestDatabase(seed: true);
    await populate(source);
    target = openTestDatabase(seed: true);
    await target.settingsRepository.updateSettings(
      const SettingsCompanion(onboardingComplete: Value(true)),
    );
  });
  tearDown(() async {
    await source.close();
    await target.close();
  });

  Future<void> restoreInto(AppDatabase db, Uint8List bytes) =>
      const BackupRestoreService().restore(
        database: db,
        backup: BackupData.parse(bytes),
      );

  group('round trip', () {
    test('every table comes back equal in a fresh database', () async {
      final fresh = openTestDatabase();
      addTearDown(fresh.close);
      await fresh.settingsRepository.updateSettings(
        const SettingsCompanion(onboardingComplete: Value(true)),
      );

      await restoreInto(fresh, await backupBytes(source));

      final before = await dumpTables(source);
      final after = await dumpTables(fresh);
      for (final table in before.keys) {
        if (table == 'settings' || table == 'pendingCaptures') continue;
        expect(after[table], before[table], reason: table);
      }
      expect(before['transactions'], hasLength(4));
      expect(before['transactionTags'], hasLength(3));
      expect(before['merchantRules'], hasLength(2));
      expect(after['pendingCaptures'], isEmpty);
    });

    test('settings come back, device state stays on this phone', () async {
      final fresh = openTestDatabase();
      addTearDown(fresh.close);
      await fresh.settingsRepository.updateSettings(
        SettingsCompanion(
          onboardingComplete: const Value(true),
          smsCaptureEnabled: const Value(false),
          smsHistoryImportedAt: Value(DateTime(2026, 5, 5)),
        ),
      );

      await restoreInto(fresh, await backupBytes(source));

      final s = await fresh.settingsRepository.getSettings();
      expect(s.displayName, 'Priya "P" Singh');
      expect(s.currencyCode, 'USD');
      expect(s.monthStartDay, 5);
      expect(s.themeMode, 'light');
      expect(s.budgetAlertsEnabled, isFalse);
      expect(s.billRemindersEnabled, isTrue);
      expect(s.billReminderLeadDays, 3);
      expect(s.calculatorPad, isFalse);
      // Source had capture ON; this phone's own state wins.
      expect(s.smsCaptureEnabled, isFalse);
      expect(s.smsHistoryImportedAt, DateTime(2026, 5, 5));
      expect(s.onboardingComplete, isTrue);
    });

    test(
      'replaces what was on the phone and clears the capture queue',
      () async {
        await populate(target);
        await target.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 1,
            type: TransactionType.expense,
            categoryId: (await target.categoryRepository.getAll()).first.id,
            payee: const Value('only on this phone'),
            occurredAt: DateTime(2026, 1, 1),
          ),
        );

        await restoreInto(target, await backupBytes(source));

        final transactions = await target.transactionRepository.getAll();
        expect(
          transactions.map((t) => t.payee),
          isNot(contains('only on this phone')),
        );
        expect(transactions, hasLength(4));
        expect(await target.select(target.pendingCaptures).get(), isEmpty);
      },
    );

    test('keeps dates as the same instant', () async {
      await restoreInto(target, await backupBytes(source));
      final restored = await target.transactionRepository.getAll();
      expect(
        restored.map((t) => t.occurredAt.millisecondsSinceEpoch),
        (await source.transactionRepository.getAll()).map(
          (t) => t.occurredAt.millisecondsSinceEpoch,
        ),
      );
    });

    test('the backup file holds no SMS text or capture state', () async {
      final json = utf8.decode(await backupBytes(source));
      expect(json, isNot(contains(smsMarker)));
      expect(json, isNot(contains('rawText')));
      expect(json, isNot(contains('pendingCaptures')));
      expect(json, isNot(contains('smsCaptureEnabled')));
      expect(json, isNot(contains('fp-1')));
    });

    test('a large backup round-trips', () async {
      final categoryId = (await source.categoryRepository.getAll()).first.id;
      await source.batch((batch) {
        batch.insertAll(source.transactions, [
          for (var i = 0; i < 5000; i++)
            TransactionsCompanion.insert(
              amountPaise: 100 + i,
              type: TransactionType.expense,
              categoryId: categoryId,
              occurredAt: DateTime(2020).add(Duration(hours: i)),
            ),
        ]);
      });

      await restoreInto(target, await backupBytes(source));

      expect(await target.transactionRepository.getAll(), hasLength(5004));
    });
  });

  group('ids', () {
    test('new rows continue above the highest restored id', () async {
      final categoryId = (await source.categoryRepository.getAll()).first.id;
      await source.batch((batch) {
        batch.insertAll(source.transactions, [
          TransactionsCompanion.insert(
            id: const Value(500),
            amountPaise: 1,
            type: TransactionType.expense,
            categoryId: categoryId,
            occurredAt: DateTime(2026, 1, 1),
          ),
        ]);
      });
      final fresh = openTestDatabase();
      addTearDown(fresh.close);

      await restoreInto(fresh, await backupBytes(source));

      final newId = await fresh.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 2,
          type: TransactionType.expense,
          categoryId: categoryId,
          occurredAt: DateTime(2026, 1, 2),
        ),
      );
      expect(newId, greaterThan(500));
      final newCategory = await fresh.categoryRepository.create(
        CategoriesCompanion.insert(
          name: 'New one',
          color: '#112233',
          icon: 'category',
          kind: CategoryKind.expense,
        ),
      );
      expect(
        newCategory,
        greaterThan(
          (await source.categoryRepository.getAll())
              .map((c) => c.id)
              .reduce((a, b) => a > b ? a : b),
        ),
      );
    });

    test('ids never go backwards when the old counter was higher', () async {
      final categoryId = (await target.categoryRepository.getAll()).first.id;
      for (var i = 0; i < 20; i++) {
        await target.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: i + 1,
            type: TransactionType.expense,
            categoryId: categoryId,
            occurredAt: DateTime(2026, 1, 1),
          ),
        );
      }

      await restoreInto(target, await backupBytes(source));

      final newId = await target.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 3,
          type: TransactionType.expense,
          categoryId: (await target.categoryRepository.getAll()).first.id,
          occurredAt: DateTime(2026, 1, 2),
        ),
      );
      expect(newId, greaterThan(20));
    });
  });

  group('v1 files', () {
    Uint8List v1File() => Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'app': 'stax',
          'version': 1,
          'exportedAt': '2026-07-10T12:00:00.000',
          'categories': [
            {
              'id': 1,
              'name': 'Food',
              'color': '#FF7043',
              'icon': 'restaurant',
              'kind': 'expense',
              'sortOrder': 0,
              'archived': false,
            },
            {
              'id': 2,
              'name': 'Pay',
              'color': '#3AD13A',
              'icon': 'payments',
              'kind': 'income',
              'sortOrder': 1,
              'archived': false,
            },
          ],
          'accounts': [
            {
              'id': 1,
              'name': 'Cash',
              'type': 'cash',
              'color': '#66BB6A',
              'archived': false,
            },
          ],
          'transactions': [
            {
              'id': 1,
              'amountPaise': 12050,
              'type': 'expense',
              'categoryId': 1,
              'accountId': 1,
              'payee': 'Cafe',
              'note': null,
              'occurredAt': '2026-07-01T09:00:00.000',
              'createdAt': '2026-07-01T09:00:05.000',
              'updatedAt': '2026-07-01T09:00:05.000',
              'source': 'manual',
            },
            {
              'id': 2,
              'amountPaise': 500000,
              'type': 'income',
              'categoryId': 2,
              'accountId': null,
              'payee': null,
              'note': 'salary',
              'occurredAt': '2026-07-02T09:00:00.000',
              'createdAt': '2026-07-02T09:00:05.000',
              'updatedAt': '2026-07-02T09:00:05.000',
              'source': 'manual',
            },
          ],
          'budgets': [
            {
              'id': 1,
              'categoryId': null,
              'amountPaise': 3000000,
              'periodType': 'monthly',
              'periodStart': '2026-07-01T00:00:00.000',
              'createdAt': '2026-07-01T08:00:00.000',
            },
          ],
          'recurringRules': [
            {
              'id': 1,
              'amountPaise': 49900,
              'type': 'expense',
              'categoryId': 1,
              'accountId': null,
              'payee': 'Netflix',
              'note': null,
              'frequency': 'monthly',
              'interval': 1,
              'nextRunAt': '2026-08-17T10:00:00.000',
              'endAt': null,
              'active': true,
            },
          ],
        }),
      ),
    );

    test('restore what the file carries and leave the rest alone', () async {
      final tagsBefore = await target.tagRepository.getAll();
      await populate(target);
      final tags = await target.tagRepository.getAll();
      final goals = await target.savingsGoalRepository.getAll();
      expect(tags, isNotEmpty);
      expect(tagsBefore, isEmpty);

      final data = BackupData.parse(v1File());
      expect(data.isLegacy, isTrue);
      await const BackupRestoreService().restore(
        database: target,
        backup: data,
      );

      expect(await target.categoryRepository.getAll(), hasLength(2));
      expect(await target.accountRepository.getAll(), hasLength(1));
      final transactions = await target.transactionRepository.getAll();
      expect(transactions.map((t) => t.amountPaise), [500000, 12050]);
      expect(transactions.last.createdAt, DateTime(2026, 7, 1, 9, 0, 5));
      expect(await target.budgetRepository.getAll(), hasLength(1));
      // Not in a v1 file: left alone.
      expect(await target.tagRepository.getAll(), tags);
      expect(await target.savingsGoalRepository.getAll(), goals);
      final settings = await target.settingsRepository.getSettings();
      expect(settings.currencyCode, 'USD');
    });

    test('rules without an anchor get the day they next run on', () async {
      final data = BackupData.parse(v1File());
      expect(data.recurringRules.single.anchorDay, 17);
      expect(data.transactions.first.receiptPath, isNull);
      expect(data.transactions.first.source, TransactionSource.manual);
    });

    test('the old exporter output restores', () async {
      // Shape written by the pre-v2 BackupService, key for key.
      final old = {
        'app': 'stax',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        ...(jsonDecode(utf8.decode(v1File())) as Map<String, dynamic>)
          ..remove('app')
          ..remove('version')
          ..remove('exportedAt'),
      };
      final fresh = openTestDatabase();
      addTearDown(fresh.close);

      await restoreInto(
        fresh,
        Uint8List.fromList(utf8.encode(jsonEncode(old))),
      );

      expect(await fresh.transactionRepository.getAll(), hasLength(2));
      expect(
        (await fresh.recurringRuleRepository.getAll()).single.anchorDay,
        17,
      );
    });
  });

  group('atomicity', () {
    test('a failure part way through leaves every table untouched', () async {
      await populate(target);
      final before = await dumpTables(target);
      final good = BackupData.parse(await backupBytes(source));
      // Passes parsing in spirit but breaks at insert time: a transaction
      // whose category is not in the file. Categories, accounts and rules
      // are already swapped in when it fails.
      final broken = BackupData(
        version: backupVersion,
        categories: good.categories,
        accounts: good.accounts,
        transactions: [
          good.transactions.first,
          Transaction(
            id: 9999,
            amountPaise: 1,
            type: TransactionType.expense,
            categoryId: 424242,
            occurredAt: DateTime(2026, 1, 1),
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
            source: TransactionSource.manual,
            excludeFromBudget: false,
          ),
        ],
        budgets: good.budgets,
        recurringRules: good.recurringRules,
        tags: good.tags,
        transactionTags: const [],
        savingsGoals: good.savingsGoals,
        settings: const BackupSettings(currencyCode: 'EUR'),
        merchantRules: good.merchantRules,
        captureAccountLinks: good.captureAccountLinks,
      );

      await expectLater(
        const BackupRestoreService().restore(database: target, backup: broken),
        throwsA(isA<BackupRestoreException>()),
      );

      expect(await dumpTables(target), before);
      expect(
        (await target.settingsRepository.getSettings()).currencyCode,
        'USD',
      );
    });

    test('a duplicate id at insert time rolls everything back', () async {
      await populate(target);
      final before = await dumpTables(target);
      final good = BackupData.parse(await backupBytes(source));
      final broken = BackupData(
        version: backupVersion,
        categories: good.categories,
        accounts: good.accounts,
        transactions: [good.transactions.first, good.transactions.first],
        budgets: good.budgets,
        recurringRules: good.recurringRules,
      );

      await expectLater(
        const BackupRestoreService().restore(database: target, backup: broken),
        throwsA(isA<BackupRestoreException>()),
      );

      expect(await dumpTables(target), before);
    });

    test('no safety copy means no restore', () async {
      await populate(target);
      final before = await dumpTables(target);

      await expectLater(
        const BackupRestoreService().restore(
          database: target,
          backup: BackupData.parse(await backupBytes(source)),
          snapshots: _BrokenStore(),
        ),
        throwsA(
          isA<BackupRestoreException>().having(
            (e) => e.message,
            'message',
            contains('safety copy'),
          ),
        ),
      );

      expect(await dumpTables(target), before);
    });
  });

  group('safety snapshot', () {
    test('holds the data that was replaced', () async {
      await populate(target);
      final store = MemorySnapshotStore();

      await const BackupRestoreService().restore(
        database: target,
        backup: BackupData.parse(await backupBytes(source)),
        snapshots: store,
        now: DateTime.utc(2026, 11, 28, 10, 30, 15, 123),
      );

      expect(store.files.keys, ['pre-restore-20261128-103015-123.json']);
      final saved = BackupData.parse(
        Uint8List.fromList(utf8.encode(store.files.values.single)),
      );
      expect(saved.transactions, hasLength(4));
      expect(store.files.values.single, isNot(contains(smsMarker)));
    });

    test('keeps only the latest two', () async {
      final store = MemorySnapshotStore();
      store.files['notes.txt'] = 'not ours';
      for (var i = 1; i <= 4; i++) {
        await const BackupRestoreService().restore(
          database: target,
          backup: BackupData.parse(await backupBytes(source)),
          snapshots: store,
          now: DateTime.utc(2026, 11, 28, 10, i),
        );
      }

      expect(store.files.keys.toList()..sort(), [
        'notes.txt',
        'pre-restore-20261128-100300-000.json',
        'pre-restore-20261128-100400-000.json',
      ]);
    });

    test('snapshot names sort by time', () {
      final a = snapshotName(DateTime.utc(2026, 1, 9, 23, 59, 59, 999));
      final b = snapshotName(DateTime.utc(2026, 1, 10));
      expect(a.compareTo(b), lessThan(0));
    });

    test('directory store writes, lists and prunes real files', () async {
      final dir = await Directory.systemTemp.createTemp('stax_snap_test');
      addTearDown(() => dir.delete(recursive: true));
      final store = DirectorySnapshotStore(Directory('${dir.path}/backups'));

      expect(await store.list(), isEmpty);
      for (var i = 1; i <= 3; i++) {
        await store.write(snapshotName(DateTime.utc(2026, 1, i)), '{"n":$i}');
      }
      await pruneSnapshots(store);

      final names = (await store.list())..sort();
      expect(names, [
        'pre-restore-20260102-000000-000.json',
        'pre-restore-20260103-000000-000.json',
      ]);
      await store.delete(names.first);
      await store.delete('missing.json');
      expect(await store.list(), hasLength(1));
    });
  });
}

class _BrokenStore implements SnapshotStore {
  @override
  Future<void> write(String name, String content) =>
      throw const FileSystemException('disk full');

  @override
  Future<List<String>> list() async => const [];

  @override
  Future<void> delete(String name) async {}

  @override
  Future<void> deleteAll() async {}

  @override
  String pathOf(String name) => name;
}
