import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/analytics/analytics_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    foodId = (await db.categoryRepository.getAll()).first.id;
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> spend(int paise, DateTime at) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: at,
      payee: const Value('x'),
    ),
  );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const AnalyticsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Finder dailyAvg(int paise) => find.descendant(
    of: find.ancestor(
      of: find.text('Daily avg'),
      matching: find.byType(Container),
    ),
    matching: find.text(formatRupees(paise)),
  );

  group('daily average divides by the days that have happened', () {
    testWidgets('day 1 divides by one, not zero', (tester) async {
      appNow = () => DateTime(2026, 11, 1, 0, 0, 1);
      await spend(30000, DateTime(2026, 11, 1));
      await pump(tester);
      expect(dailyAvg(30000), findsWidgets);
      await drain(tester);
    });

    testWidgets('mid month divides by the elapsed days', (tester) async {
      appNow = () => DateTime(2026, 11, 10, 18);
      await spend(100000, DateTime(2026, 11, 3));
      await pump(tester);
      expect(dailyAvg(10000), findsWidgets);
      await drain(tester);
    });

    testWidgets('the last day of February divides by 28', (tester) async {
      appNow = () => DateTime(2027, 2, 28, 23, 59, 59);
      await spend(280000, DateTime(2027, 2, 5));
      await pump(tester);
      expect(dailyAvg(10000), findsWidgets);
      await drain(tester);
    });

    testWidgets('a month with no spend averages zero without dividing it', (
      tester,
    ) async {
      appNow = () => DateTime(2026, 11, 15);
      await spend(100, DateTime(2020, 1, 1));
      await pump(tester);
      expect(dailyAvg(0), findsWidgets);
      await drain(tester);
    });
  });

  testWidgets('the calendar follows the month across a rollover', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 30, 23, 59, 50);
    await spend(100, DateTime(2026, 11, 2));
    await pump(tester);
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('November 2026'), findsOneWidget);

    appNow = () => DateTime(2026, 12, 1, 0, 0, 5);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AnalyticsScreen)),
    );
    container.read(currentMonthProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('December 2026'), findsOneWidget);
    await drain(tester);
  });

  testWidgets('a month the user paged to resets at the rollover', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 30, 23, 59, 50);
    await spend(100, DateTime(2026, 10, 2));
    await spend(100, DateTime(2026, 11, 2));
    await pump(tester);
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('heatmap-nav-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('October 2026'), findsOneWidget);

    appNow = () => DateTime(2026, 12, 1, 0, 0, 5);
    ProviderScope.containerOf(
      tester.element(find.byType(AnalyticsScreen)),
    ).read(currentMonthProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('October 2026'), findsNothing);
    await drain(tester);
  });

  testWidgets('a resume inside the month keeps the month the user paged to', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 20, 9);
    await spend(100, DateTime(2026, 10, 2));
    await pump(tester);
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('heatmap-nav-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('October 2026'), findsOneWidget);

    appNow = () => DateTime(2026, 11, 21, 8);
    ProviderScope.containerOf(
      tester.element(find.byType(AnalyticsScreen)),
    ).read(currentMonthProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('October 2026'), findsOneWidget);
    await drain(tester);
  });

  testWidgets('the daily average moves at midnight without any data change', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 10, 23, 59, 59);
    await spend(100000, DateTime(2026, 11, 3));
    await pump(tester);
    expect(dailyAvg(10000), findsWidgets);

    appNow = () => DateTime(2026, 11, 11);
    ProviderScope.containerOf(
      tester.element(find.byType(AnalyticsScreen)),
    ).read(todayProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 1,000 over 11 days is 90.909..., shown to the paisa (never rounded up).
    expect(dailyAvg(9090), findsWidgets);
    expect(find.text('₹90.90'), findsWidgets);
    await drain(tester);
  });
}
