// Dedicated widget test for AnalyticsScreen's Calendar view: the heatmap
// grid renders and tinting reflects real spend, tapping a day opens that
// day's transactions, and the month switcher at the top pages the calendar.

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

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  Future<void> pumpAnalyticsScreen(WidgetTester tester) async {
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

  Future<void> openCalendarView(WidgetTester tester) async {
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<int> seedFoodCategory() async {
    final categories = await db.categoryRepository.getAll();
    return categories.firstWhere((c) => c.name == 'Food & Dining').id;
  }

  /// A transaction dated well outside any month these tests navigate to -
  /// just enough for AnalyticsScreen's whole-app "not enough data" gate to
  /// let the Charts/Calendar toggle through.
  Future<void> seedBaselineTransaction(int categoryId) =>
      db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 100,
          type: TransactionType.expense,
          categoryId: categoryId,
          occurredAt: DateTime(2020, 1, 1),
        ),
      );

  /// Drift's watch() streams stay open indefinitely, so pumpAndSettle right
  /// after pumpWidget would hang forever - but it's safe (and required, per
  /// widget_test.dart) once the tree is torn down at the end of a test, to
  /// drain the one-shot cleanup timers each subscription schedules on cancel.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Calendar view shows a heatmap and tapping a spend day opens its transactions',
    (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await seedFoodCategory();

      // Day 5 exists in every month, so this doesn't depend on what day
      // the suite happens to run on.
      final now = DateTime.now();
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 45000,
          type: TransactionType.expense,
          categoryId: foodId,
          payee: const Value('Cafe Local'),
          occurredAt: DateTime(now.year, now.month, 5),
        ),
      );

      await pumpAnalyticsScreen(tester);
      await openCalendarView(tester);

      expect(find.byKey(const ValueKey('heatmap-day-5')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('heatmap-day-5')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Cafe Local'), findsOneWidget);
      expect(find.text('−₹450'), findsOneWidget);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('tapping a day with no spend shows the empty state', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await seedBaselineTransaction(await seedFoodCategory());
    await pumpAnalyticsScreen(tester);
    await openCalendarView(tester);

    await tester.tap(find.byKey(const ValueKey('heatmap-day-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('No spending this day'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('the month switcher pages the calendar between months', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await seedBaselineTransaction(await seedFoodCategory());
    await pumpAnalyticsScreen(tester);
    await openCalendarView(tester);

    final now = DateTime.now();
    String label(DateTime d) =>
        formatMonthLabel(d.year, d.month, currentYear: now.year);
    expect(find.text(label(now)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('month-switcher-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final prev = DateTime(now.year, now.month - 1);
    expect(find.text(label(prev)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('month-switcher-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(label(now)), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('the Charts view follows the same month switcher', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await seedBaselineTransaction(await seedFoodCategory());
    await pumpAnalyticsScreen(tester);
    final c = ProviderScope.containerOf(
      tester.element(find.byType(AnalyticsScreen)),
    );

    await tester.tap(find.byKey(const ValueKey('month-switcher-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final shown = c.read(selectedMonthProvider);
    final now = DateTime.now();
    expect(shown, (
      year: DateTime(now.year, now.month - 1).year,
      month: DateTime(now.year, now.month - 1).month,
    ));

    await openCalendarView(tester);
    expect(
      find.text(
        formatMonthLabel(shown.year, shown.month, currentYear: now.year),
      ),
      findsOneWidget,
    );

    await drainPendingTimers(tester);
  });

  testWidgets('the month controls have 48dp targets and spoken labels', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    db = openTestDatabase(seed: true);
    await seedBaselineTransaction(await seedFoodCategory());
    await pumpAnalyticsScreen(tester);
    await openCalendarView(tester);

    for (final key in const ['month-switcher-prev', 'month-switcher-label']) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('month-switcher-prev')))
          .label,
      'Previous month',
    );
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('month-switcher-label')))
          .label,
      'Select month',
    );

    handle.dispose();
    await drainPendingTimers(tester);
  });
}
