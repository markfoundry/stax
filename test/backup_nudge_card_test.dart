// Widget tests for the Home "Back up your data" card: when it shows, what
// "Not now" and a finished backup remember, and that Home carries it.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup/backup_status.dart';
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/home/backup_nudge_card.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = openTestDatabase(seed: true);
    categoryId = (await db.categoryRepository.getAll()).first.id;
  });
  tearDown(() => db.close());

  /// [count] transactions, the oldest [oldestDaysAgo] days back.
  Future<void> seed(int count, {int oldestDaysAgo = 20}) async {
    final now = DateTime.now();
    await db.batch((batch) {
      batch.insertAll(db.transactions, [
        for (var i = 0; i < count; i++)
          TransactionsCompanion.insert(
            amountPaise: 100 + i,
            type: TransactionType.expense,
            categoryId: categoryId,
            occurredAt: now.subtract(
              Duration(days: oldestDaysAgo - (i * oldestDaysAgo ~/ count)),
            ),
          ),
      ]);
    });
  }

  Future<void> pump(
    WidgetTester tester, {
    Widget child = const Scaffold(body: BackupNudgeCard()),
    Future<bool> Function(AppDatabase)? sharer,
  }) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          if (sharer != null) backupSharerProvider.overrideWithValue(sharer),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: child),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  final cardText = find.text('Back up your data');

  testWidgets('hidden with fewer than 10 transactions', (tester) async {
    await seed(9, oldestDaysAgo: 60);
    await pump(tester);

    expect(cardText, findsNothing);
    await drain(tester);
  });

  testWidgets('hidden for a new user whose data is under a week old', (
    tester,
  ) async {
    await seed(12, oldestDaysAgo: 3);
    await pump(tester);

    expect(cardText, findsNothing);
    await drain(tester);
  });

  testWidgets('shown with 10+ transactions and no backup yet', (tester) async {
    await seed(12);
    await pump(tester);

    expect(cardText, findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.text('Back up now'), findsOneWidget);
    await drain(tester);
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    await seed(12);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);
    tester.view.physicalSize = const Size(840, 9000);
    await tester.pump();

    expect(cardText, findsOneWidget);
    expect(tester.takeException(), isNull);
    await drain(tester);
  });

  testWidgets('hidden after a recent backup, back after 30 days', (
    tester,
  ) async {
    await seed(12, oldestDaysAgo: 90);
    SharedPreferences.setMockInitialValues({
      BackupStatusStore.lastBackupKey: DateTime.now()
          .subtract(const Duration(days: 3))
          .millisecondsSinceEpoch,
    });
    await pump(tester);
    expect(cardText, findsNothing);
    await drain(tester);

    SharedPreferences.setMockInitialValues({
      BackupStatusStore.lastBackupKey: DateTime.now()
          .subtract(const Duration(days: 45))
          .millisecondsSinceEpoch,
    });
    await pump(tester);
    expect(cardText, findsOneWidget);
    await drain(tester);
  });

  testWidgets('Not now hides it and remembers a 14 day snooze', (tester) async {
    await seed(12);
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey('backup-nudge-dismiss-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(cardText, findsNothing);
    final status = await const BackupStatusStore().load();
    final days = status.snoozedUntil!.difference(DateTime.now()).inDays;
    expect(days, anyOf(13, 14));
    expect(status.lastBackupAt, isNull);
    await drain(tester);
  });

  testWidgets('a snooze from an earlier session keeps it hidden', (
    tester,
  ) async {
    await seed(12);
    SharedPreferences.setMockInitialValues({
      BackupStatusStore.snoozedUntilKey: DateTime.now()
          .add(const Duration(days: 5))
          .millisecondsSinceEpoch,
    });
    await pump(tester);

    expect(cardText, findsNothing);
    await drain(tester);
  });

  testWidgets('a finished backup hides it and is remembered', (tester) async {
    await seed(12);
    var shared = 0;
    await pump(
      tester,
      sharer: (_) async {
        shared++;
        return true;
      },
    );

    await tester.tap(find.byKey(const ValueKey('backup-nudge-backup-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(shared, 1);
    expect(cardText, findsNothing);
    final status = await const BackupStatusStore().load();
    expect(
      DateTime.now().difference(status.lastBackupAt!).inMinutes,
      lessThan(1),
    );
    await drain(tester);
  });

  testWidgets('closing the share sheet records nothing and keeps the card', (
    tester,
  ) async {
    await seed(12);
    await pump(tester, sharer: (_) async => false);

    await tester.tap(find.byKey(const ValueKey('backup-nudge-backup-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(cardText, findsOneWidget);
    expect((await const BackupStatusStore().load()).lastBackupAt, isNull);
    await drain(tester);
  });

  testWidgets('a share that fails says so and keeps the card', (tester) async {
    await seed(12);
    await pump(
      tester,
      child: const Scaffold(body: BackupNudgeCard()),
      sharer: (_) async => throw StateError('no share'),
    );

    await tester.tap(find.byKey(const ValueKey('backup-nudge-backup-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Backup failed'), findsOneWidget);
    expect(cardText, findsOneWidget);
    expect((await const BackupStatusStore().load()).lastBackupAt, isNull);
    await drain(tester);
  });

  testWidgets('Home carries the card', (tester) async {
    await seed(12);
    await pump(tester, child: const HomeScreen());

    expect(cardText, findsOneWidget);
    await drain(tester);
  });

  testWidgets('Home puts the card below the hero, not above it', (
    tester,
  ) async {
    await seed(12);
    await pump(tester, child: const HomeScreen());

    final hero = tester.getTopLeft(find.text('Spent this month')).dy;
    final figure = tester.getTopLeft(find.text('No budget set')).dy;
    final card = tester.getTopLeft(cardText).dy;
    expect(card, greaterThan(hero));
    expect(card, greaterThan(figure));
    // The whole hero (down to its Spent / Income row) comes first.
    expect(card, greaterThan(tester.getBottomLeft(find.text('Income')).dy));
    await drain(tester);
  });
}
