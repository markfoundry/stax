import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/analytics/analytics_screen.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/ui/widgets/category_donut.dart';
import 'package:stax/ui/widgets/category_breakdown.dart';

import 'test_utils.dart';

// Spend per category, largest first. "Rent" and "Gifts" are custom; the two
// smallest fold into "Everything else".
const _spend = {
  'Rent': 900000,
  'Food': 800000,
  'Shopping': 700000,
  'Bills': 600000,
  'Transport': 500000,
  'Groceries': 400000,
  'Health': 30000,
  'Gifts': 20000,
};

CategorySpend _cs(String name, int paise) => CategorySpend(
  categoryId: name.hashCode,
  categoryName: name,
  categoryColor: '#123456',
  totalPaise: paise,
);

void main() {
  group('breakdownSlices', () {
    final colors = AppTheme.dark.extension<StaxColors>()!;
    final slices = breakdownSlices([
      for (final e in _spend.entries) _cs(e.key, e.value),
    ], colors);

    test('top 6 by spend, largest first, then Everything else last', () {
      expect(slices.map((s) => s.label), [
        'Rent',
        'Food',
        'Shopping',
        'Bills',
        'Transport',
        'Groceries',
        kEverythingElse,
      ]);
      expect(slices.last.paise, 50000);
      expect(slices.last.color, colors.categories.other);
    });

    test('a lone neutral category keeps its name and sorts by amount', () {
      final result = breakdownSlices([
        _cs('Food', 800000),
        _cs('Other', 300000),
        _cs('Shopping', 200000),
      ], colors);
      expect(result.map((s) => s.label), ['Food', 'Other', 'Shopping']);
      expect(result[1].paise, 300000);
      expect(result[1].color, colors.categories.other);
    });

    test('several folded categories become one Everything else', () {
      final result = breakdownSlices([
        _cs('Food', 800000),
        _cs('Other', 300000),
        _cs('Entertainment', 100000),
      ], colors);
      expect(result.map((s) => s.label), ['Food', kEverythingElse]);
      expect(result.last.paise, 400000);
    });

    test('a lone category past the top 6 keeps its name and colour', () {
      final result = breakdownSlices([
        for (final e in _spend.entries.take(7)) _cs(e.key, e.value),
      ], colors);
      expect(result, hasLength(7));
      expect(result.last.label, 'Health');
      expect(result.last.paise, 30000);
    });

    test('zero spend is dropped', () {
      expect(breakdownSlices([_cs('Food', 0)], colors), isEmpty);
    });

    test('state colors never fill a slice', () {
      for (final s in slices) {
        expect(s.color, isNot(colors.warn));
        expect(s.color, isNot(colors.crit));
        expect(s.color, isNot(colors.good));
      }
    });
  });

  group('Home breakdown', () {
    late AppDatabase db;

    setUp(() async {
      db = openTestDatabase();
      final now = DateTime.now();
      for (final e in _spend.entries) {
        final id = await db.categoryRepository.create(
          CategoriesCompanion.insert(
            name: e.key,
            color: '#123456',
            icon: 'category',
            kind: CategoryKind.expense,
          ),
        );
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: e.value,
            type: TransactionType.expense,
            categoryId: id,
            occurredAt: DateTime(now.year, now.month, 1, 0, 1),
          ),
        );
      }
    });

    tearDown(() => db.close());

    Future<void> pump(
      WidgetTester tester,
      Widget home, {
      double scale = 1,
    }) async {
      tester.view.physicalSize = const Size(1080, 9000);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> drain(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    testWidgets('donut with the month total, one labeled row per slice', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, const HomeScreen());

      expect(find.byType(CategoryDonut), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('breakdown-total'))).data,
        formatRupees(3950000),
      );
      expect(
        find.bySemanticsLabel('Total spent, ${formatRupees(3950000)}'),
        findsOneWidget,
      );
      // Food is 800000 of 3950000, about 20%.
      expect(
        find.bySemanticsLabel('Food, ${formatRupees(800000)}, 20% of spending'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '$kEverythingElse, ${formatRupees(50000)}, 1% of spending',
        ),
        findsOneWidget,
      );
      handle.dispose();
      await drain(tester);
    });

    testWidgets('largest category is listed first', (tester) async {
      await pump(tester, const HomeScreen());
      Finder inCard(String text) => find.descendant(
        of: find.byType(CategoryBreakdown),
        matching: find.text(text),
      );
      final rent = tester.getTopLeft(inCard('Rent'));
      final food = tester.getTopLeft(inCard('Food'));
      final other = tester.getTopLeft(inCard(kEverythingElse));
      expect(rent.dy, lessThan(food.dy));
      expect(food.dy, lessThan(other.dy));
      await drain(tester);
    });

    testWidgets('no overflow at 1.3x and 2x text', (tester) async {
      for (final scale in [1.3, 2.0]) {
        await pump(tester, const HomeScreen(), scale: scale);
        expect(tester.takeException(), isNull, reason: 'scale $scale');
        expect(find.text(kEverythingElse), findsOneWidget);
        await drain(tester);
      }
    });

    testWidgets('legend sits under the donut on a narrow card', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              child: CategoryBreakdown(
                slices: const [
                  BreakdownSlice(
                    label: 'Food',
                    paise: 800000,
                    color: Colors.orange,
                  ),
                  BreakdownSlice(label: 'Rent', paise: 100, color: Colors.blue),
                ],
                currency: defaultCurrency,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final donut = tester.getBottomLeft(find.byType(CategoryDonut));
      expect(tester.getTopLeft(find.text('Food')).dy, greaterThan(donut.dy));
      // A sliver reads "<1%", never "0%".
      expect(find.text('<1%'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('Insights shows the donut', (tester) async {
      await pump(tester, const AnalyticsScreen());
      expect(find.text('Insights'), findsOneWidget);
      expect(find.byType(CategoryDonut), findsOneWidget);
      await drain(tester);
    });
  });
}
