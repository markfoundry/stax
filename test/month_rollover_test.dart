import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/main.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  tearDown(() => appNow = DateTime.now);

  group('selected month follows the clock', () {
    ProviderContainer container() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    void advance(ProviderContainer c, DateTime to) {
      appNow = () => to;
      c.read(currentMonthProvider.notifier).syncToNow();
    }

    test('30 Nov 23:59:59 stays November, 1 Dec 00:00:00 is December', () {
      appNow = () => DateTime(2026, 11, 30, 23, 59, 59);
      final c = container();
      expect(c.read(selectedMonthProvider), (year: 2026, month: 11));

      advance(c, DateTime(2026, 11, 30, 23, 59, 59, 999));
      expect(c.read(selectedMonthProvider), (year: 2026, month: 11));

      advance(c, DateTime(2026, 12, 1));
      expect(c.read(selectedMonthProvider), (year: 2026, month: 12));
    });

    test('31 Dec rolls into January of the next year', () {
      appNow = () => DateTime(2026, 12, 31, 23, 59, 59);
      final c = container();
      expect(c.read(selectedMonthProvider), (year: 2026, month: 12));
      advance(c, DateTime(2027, 1, 1));
      expect(c.read(selectedMonthProvider), (year: 2027, month: 1));
    });

    test('28 Feb rolls to March in 2027, 29 Feb is still February in 2028', () {
      appNow = () => DateTime(2027, 2, 28, 23, 59, 59);
      var c = container();
      advance(c, DateTime(2027, 3, 1));
      expect(c.read(selectedMonthProvider), (year: 2027, month: 3));

      appNow = () => DateTime(2028, 2, 28, 23, 59, 59);
      c = container();
      advance(c, DateTime(2028, 2, 29, 12));
      expect(c.read(selectedMonthProvider), (year: 2028, month: 2));
      advance(c, DateTime(2028, 3, 1));
      expect(c.read(selectedMonthProvider), (year: 2028, month: 3));
    });

    test('today only changes when the calendar day does', () {
      appNow = () => DateTime(2026, 11, 30, 9);
      final c = container();
      expect(c.read(todayProvider), DateTime(2026, 11, 30));
      appNow = () => DateTime(2026, 11, 30, 23, 59, 59);
      c.read(todayProvider.notifier).syncToNow();
      expect(c.read(todayProvider), DateTime(2026, 11, 30));
      appNow = () => DateTime(2026, 12, 1);
      c.read(todayProvider.notifier).syncToNow();
      expect(c.read(todayProvider), DateTime(2026, 12, 1));
    });
  });

  group('a live process crossing the 1st', () {
    late AppDatabase db;
    late int foodId;
    late int budgetId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = openTestDatabase(seed: true);
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(onboardingComplete: Value(true)),
      );
      foodId = (await db.categoryRepository.getAll()).first.id;
      budgetId = await db.budgetRepository.create(
        BudgetsCompanion.insert(
          amountPaise: 1000000,
          periodStart: DateTime(2026, 11),
        ),
      );
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 300000,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(2026, 11, 29, 12),
        ),
      );
      // Rent due on the 1st: must materialize without a cold start.
      await db.recurringRuleRepository.create(
        RecurringRulesCompanion.insert(
          amountPaise: 900000,
          type: TransactionType.expense,
          categoryId: foodId,
          frequency: RecurringFrequency.monthly,
          nextRunAt: DateTime(2026, 12, 1),
        ),
      );
    });

    tearDown(() => db.close());

    Future<void> pumpApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 7200);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const StaxApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> drain(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    Future<void> settle(WidgetTester tester) async {
      // Real async drift work needs the event loop, not just fake time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('midnight timer moves the month, posts rent, re-arms alerts', (
      tester,
    ) async {
      appNow = () => DateTime(2026, 11, 30, 23, 59, 50);
      await pumpApp(tester);
      expect(find.text('November'), findsOneWidget);

      // The app is left open; midnight passes with no lifecycle event.
      appNow = () => DateTime(2026, 12, 1, 0, 0, 2);
      await tester.pump(const Duration(seconds: 12));
      await settle(tester);

      expect(find.text('December'), findsOneWidget);
      expect(find.text('November'), findsNothing);

      final rent = (await db.transactionRepository.getAll()).where(
        (t) => t.occurredAt == DateTime(2026, 12, 1),
      );
      expect(rent, hasLength(1));

      // The carried budget now measures December: rent alone is 90%, so the
      // alert watermark is written under the December key, not November's.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('budget_alert_tier_${budgetId}_2026-12'), isNotNull);

      await drain(tester);
    });

    testWidgets('a warm resume days later lands on the new month', (
      tester,
    ) async {
      appNow = () => DateTime(2026, 11, 29, 20);
      await pumpApp(tester);
      expect(find.text('November'), findsOneWidget);

      appNow = () => DateTime(2026, 12, 2, 8);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await settle(tester);

      expect(find.text('December'), findsOneWidget);
      expect(await db.transactionRepository.getAll(), hasLength(2));

      await drain(tester);
    });
  });
}
