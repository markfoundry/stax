// Widget test for Settings > Backup & restore > Restore from backup: pick,
// validate, confirm, replace, and everything staying put when it should.

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup/snapshot_store.dart';
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/capture_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/settings/settings_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'backup_test_utils.dart';
import 'memory_snapshot_store.dart';
import 'test_utils.dart';

class _FakePicker extends BackupFilePicker {
  _FakePicker(this.bytes);
  final Uint8List? bytes;
  int picks = 0;

  @override
  Future<Uint8List?> pick() async {
    picks++;
    return bytes;
  }
}

class _BrokenStore implements SnapshotStore {
  @override
  Future<void> write(String name, String content) async =>
      throw StateError('disk full');

  @override
  Future<List<String>> list() async => const [];

  @override
  Future<void> delete(String name) async {}

  @override
  Future<void> deleteAll() async {}

  @override
  String pathOf(String name) => name;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late AppDatabase source;
  late MemorySnapshotStore store;

  setUp(() async {
    source = openTestDatabase(seed: true);
    await populate(source);
    db = openTestDatabase(seed: true);
    store = MemorySnapshotStore();
  });
  tearDown(() async {
    await source.close();
    await db.close();
  });

  Future<void> pumpSettings(
    WidgetTester tester, {
    required Uint8List? file,
    SnapshotStore? snapshots,
    bool smsCapture = false,
  }) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          backupFilePickerProvider.overrideWithValue(_FakePicker(file)),
          snapshotStoreProvider.overrideWithValue(
            () async => snapshots ?? store,
          ),
          smsCaptureFeatureProvider.overrideWithValue(smsCapture),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: const SettingsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> startRestore(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('settings-backup-restore')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('backup-sheet-restore-backup')));
    await settle(tester);
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> addThreeRules() async {
    final categoryId = (await db.categoryRepository.getAll()).first.id;
    for (var i = 0; i < 3; i++) {
      await db.recurringRuleRepository.create(
        RecurringRulesCompanion.insert(
          amountPaise: 100 + i,
          type: TransactionType.expense,
          categoryId: categoryId,
          frequency: RecurringFrequency.monthly,
          nextRunAt: DateTime(2030, 1, 1 + i),
        ),
      );
    }
  }

  testWidgets('the sheet says what a backup holds and what restore does', (
    tester,
  ) async {
    await pumpSettings(tester, file: null);

    await tester.tap(find.byKey(const ValueKey('settings-backup-restore')));
    await settle(tester);

    // No SMS capture in this build, so no SMS wording.
    expect(find.textContaining('SMS'), findsNothing);
    expect(find.text('Back up now'), findsOneWidget);
    expect(
      find.text('Replaces everything on this phone with a backup file'),
      findsOneWidget,
    );
    expect(find.text('Save a full JSON snapshot'), findsNothing);

    await drain(tester);
  });

  testWidgets('confirm shows what is in the file, then replaces everything', (
    tester,
  ) async {
    await addThreeRules();
    await pumpSettings(tester, file: await backupBytes(source));
    expect(find.text('3 active'), findsOneWidget);
    expect(find.textContaining('INR'), findsOneWidget);

    await startRestore(tester);

    expect(
      find.text('Replace everything on this phone with this backup?'),
      findsOneWidget,
    );
    expect(
      find.textContaining('4 transactions, 28 Feb 2025 to 8 Nov 2026'),
      findsOneWidget,
    );
    expect(
      find.textContaining('2 budgets, 2 goals, 2 recurring rules'),
      findsOneWidget,
    );
    // Nothing has changed before the user confirms.
    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(store.files, isEmpty);

    await tester.tap(find.text('Replace everything'));
    await settle(tester);

    expect(await db.transactionRepository.getAll(), hasLength(4));
    expect(find.text('Backup restored'), findsOneWidget);
    expect(store.files.keys.single, startsWith('pre-restore-'));
    // The screen reads through streams, so it already shows the new data.
    expect(find.text('1 active'), findsOneWidget);
    expect(find.text('3 active'), findsNothing);
    expect(find.textContaining('USD'), findsOneWidget);
    expect(find.text('Priya "P" Singh'), findsOneWidget);

    await drain(tester);
  });

  testWidgets('cancel leaves everything as it was', (tester) async {
    await addThreeRules();
    await pumpSettings(tester, file: await backupBytes(source));

    await startRestore(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);

    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(await db.recurringRuleRepository.getAll(), hasLength(3));
    expect(store.files, isEmpty);
    expect(find.text('Backup restored'), findsNothing);

    await drain(tester);
  });

  testWidgets('a wrong file is explained and nothing changes', (tester) async {
    await addThreeRules();
    await pumpSettings(
      tester,
      file: Uint8List.fromList(utf8.encode('date,amount\n2026-01-01,5')),
    );

    await startRestore(tester);

    expect(find.text("Can't restore this file"), findsOneWidget);
    expect(find.textContaining('not a Stax backup'), findsOneWidget);
    expect(find.text('Replace everything'), findsNothing);
    await tester.tap(find.text('OK'));
    await settle(tester);

    expect(await db.recurringRuleRepository.getAll(), hasLength(3));
    expect(store.files, isEmpty);

    await drain(tester);
  });

  testWidgets('a newer backup asks the user to update Stax', (tester) async {
    final newer =
        jsonDecode(utf8.decode(await backupBytes(source)))
              as Map<String, dynamic>
          ..['version'] = 9;
    await pumpSettings(
      tester,
      file: Uint8List.fromList(utf8.encode(jsonEncode(newer))),
    );

    await startRestore(tester);

    expect(find.textContaining('newer version of Stax'), findsOneWidget);
    expect(await db.transactionRepository.getAll(), isEmpty);

    await drain(tester);
  });

  testWidgets('cancelling the picker does nothing', (tester) async {
    await addThreeRules();
    await pumpSettings(tester, file: null);

    await startRestore(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(await db.recurringRuleRepository.getAll(), hasLength(3));

    await drain(tester);
  });

  testWidgets('no safety copy means a plain error and untouched data', (
    tester,
  ) async {
    await addThreeRules();
    await pumpSettings(
      tester,
      file: await backupBytes(source),
      snapshots: _BrokenStore(),
    );

    await startRestore(tester);
    await tester.tap(find.text('Replace everything'));
    await settle(tester);

    expect(find.text('Restore failed'), findsOneWidget);
    expect(find.textContaining('safety copy'), findsWidgets);
    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(await db.recurringRuleRepository.getAll(), hasLength(3));

    await drain(tester);
  });
}
