// Insights charts: one toggle at the top, the Spending | Income switch in the
// chart card, a compact label on every monthly bar, the current month marked
// "so far", tap-for-exact, and the donut centre showing the full amount.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/analytics/analytics_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/widgets/monthly_trend_bars.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    foodId = (await db.categoryRepository.getAll()).first.id;
    appNow = () => DateTime(2026, 11, 28, 12);
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> add(
    int paise,
    DateTime at, {
    TransactionType type = TransactionType.expense,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: type,
      categoryId: foodId,
      occurredAt: at,
      payee: const Value('x'),
    ),
  );

  Future<void> pumpScreen(WidgetTester tester) async {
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

  group('the Insights screen', () {
    testWidgets('has one control up top; Spending | Income lives in the chart '
        'card', (tester) async {
      await add(1099800, DateTime(2026, 11, 3));
      await pumpScreen(tester);

      expect(find.text('Charts'), findsOneWidget);
      expect(find.text('Calendar'), findsOneWidget);
      // One Spending and one Income, both inside the trend card, which also
      // holds the title.
      expect(find.text('Spending'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      final card = find.ancestor(
        of: find.text('Monthly spend'),
        matching: find.byType(Container),
      );
      expect(
        find.descendant(of: card.first, matching: find.text('Income')),
        findsOneWidget,
      );
      // The primary control is the first thing in the body.
      expect(
        tester.getTopLeft(find.text('Charts')).dy,
        lessThan(tester.getTopLeft(find.text('Spending')).dy),
      );

      await tester.tap(find.byKey(const ValueKey('insights-kind-income')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Monthly income'), findsOneWidget);
      expect(find.text('Monthly spend'), findsNothing);
      // The toggle itself did not crossfade into a second copy.
      expect(find.text('Income'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('insights-kind-spending')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Monthly spend'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('both toggles are at least 48dp to hit', (tester) async {
      await add(1099800, DateTime(2026, 11, 3));
      await pumpScreen(tester);

      for (final finder in [
        find.ancestor(
          of: find.text('Charts'),
          matching: find.byType(Semantics),
        ),
        find.byKey(const ValueKey('insights-kind-spending')),
        find.byKey(const ValueKey('insights-kind-income')),
      ]) {
        final size = tester.getSize(finder.first);
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }

      await drain(tester);
    });

    testWidgets('every bar carries a compact amount; the last is "so far"', (
      tester,
    ) async {
      await add(1099800, DateTime(2026, 11, 3)); // this month, partial
      await add(420000, DateTime(2026, 10, 15));
      await add(11000000, DateTime(2026, 9, 9));
      await pumpScreen(tester);

      // Six bars: Jun, Jul, Aug are empty.
      expect(find.text('₹0'), findsNWidgets(3));
      expect(find.text('₹1.1L'), findsOneWidget);
      expect(find.text('₹4.2k'), findsOneWidget);
      expect(find.text('₹11k'), findsOneWidget);
      expect(find.text('so far'), findsOneWidget);
      // Under the current month, not another.
      final nov = tester.getCenter(find.text('Nov'));
      expect(tester.getCenter(find.text('so far')).dx, closeTo(nov.dx, 1));

      await drain(tester);
    });

    testWidgets('the donut centre reads like the header, not compacted', (
      tester,
    ) async {
      await add(1099800, DateTime(2026, 11, 3));
      await pumpScreen(tester);

      // The "By category" header's trailing total says the same thing.
      final header = find.ancestor(
        of: find.text('By category'),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: header.first, matching: find.text('₹10,998')),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('donut-total'))).data,
        '₹10,998',
      );

      await drain(tester);
    });
  });

  group('MonthlyTrendBars', () {
    final months = [
      for (final (m, paise) in [
        (6, 0),
        (7, 250000),
        (8, 0),
        (9, 11000000),
        (10, 420000),
        (11, 1099800),
      ])
        MonthSpend(year: 2026, month: m, totalPaise: paise),
    ];

    Future<void> pumpBars(
      WidgetTester tester, {
      DateTime? now,
      TransactionType type = TransactionType.expense,
      Currency currency = defaultCurrency,
      double textScale = 1,
    }) {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      return tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: MonthlyTrendBars(
                  months: months,
                  currency: currency,
                  type: type,
                  now: now ?? DateTime(2026, 11, 28),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('labels use the compact format on every bar', (tester) async {
      await pumpBars(tester);
      for (final label in ['₹0', '₹2.5k', '₹1.1L', '₹4.2k', '₹11k']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('₹0'), findsNWidgets(2));
    });

    testWidgets('only the month that is still running says "so far"', (
      tester,
    ) async {
      await pumpBars(tester, now: DateTime(2026, 11, 28));
      expect(find.text('so far'), findsOneWidget);

      // Looking at a finished month later on: nothing is partial.
      await pumpBars(tester, now: DateTime(2026, 12, 2));
      expect(find.text('so far'), findsNothing);
    });

    testWidgets('tapping a bar shows its exact amount, tapping again clears', (
      tester,
    ) async {
      await pumpBars(tester);
      expect(find.text('Tap a bar for the exact amount'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trend-bar-4')));
      await tester.pump();
      expect(find.text('October 2026: ₹4,200'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trend-bar-5')));
      await tester.pump();
      expect(find.text('November 2026 so far: ₹10,998'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trend-bar-5')));
      await tester.pump();
      expect(find.text('Tap a bar for the exact amount'), findsOneWidget);
    });

    testWidgets('a quiet month is still a tap target over 48dp', (
      tester,
    ) async {
      await pumpBars(tester);
      final size = tester.getSize(find.byKey(const ValueKey('trend-bar-0')));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });

    testWidgets('bars are announced with month, kind and amount', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpBars(tester);

      String label(int i) =>
          tester.getSemantics(find.byKey(ValueKey('trend-bar-$i'))).label;
      expect(label(4), 'October, spent 4,200 rupees');
      expect(label(5), 'November so far, spent 10,998 rupees');

      await pumpBars(tester, type: TransactionType.income);
      expect(label(4), 'October, earned 4,200 rupees');

      handle.dispose();
    });

    testWidgets('labels shrink instead of overflowing at a large text scale', (
      tester,
    ) async {
      await pumpBars(tester, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text('₹1.1L'), findsOneWidget);
    });
  });
}
