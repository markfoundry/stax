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
import 'package:stax/ui/widgets/category_stack.dart';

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
  group('stackSlabs', () {
    final colors = AppTheme.dark.extension<StaxColors>()!;
    final slabs = stackSlabs([
      for (final e in _spend.entries) _cs(e.key, e.value),
    ], colors);

    test('keeps the top 6 by spend plus Everything else on top', () {
      expect(slabs, hasLength(7));
      expect(slabs.last.label, kEverythingElse);
      expect(slabs.last.paise, 50000);
      expect(slabs.last.color, colors.ink3);
    });

    test('neutral Other folds into Everything else', () {
      final folded = stackSlabs([
        _cs('Food', 800000),
        _cs('Other', 300000),
        _cs('Shopping', 200000),
      ], colors);
      expect(folded.map((s) => s.label), ['Shopping', 'Food', kEverythingElse]);
      expect(folded.last.paise, 300000);
    });

    test('orders bottom-up by the fixed palette, custom after', () {
      expect(slabs.map((s) => s.label).take(6), [
        'Shopping',
        'Food',
        'Bills',
        'Transport',
        'Groceries',
        'Rent',
      ]);
    });

    test('state colors never fill a slab', () {
      for (final s in slabs) {
        expect(s.color, isNot(colors.warn));
        expect(s.color, isNot(colors.crit));
        expect(s.color, isNot(colors.good));
      }
    });
  });

  group('Home Stack', () {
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

    testWidgets('one 48dp labeled legend row per slab, no donut on Home', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, const HomeScreen());

      expect(find.byType(CategoryStack), findsOneWidget);
      expect(find.byType(CategoryDonut), findsNothing);
      final rows = find.byType(CategoryLegendRow);
      expect(rows, findsNWidgets(7));
      for (var i = 0; i < 7; i++) {
        expect(tester.getSize(rows.at(i)).height, greaterThanOrEqualTo(48));
      }
      expect(
        find.bySemanticsLabel('Food, ${formatRupees(800000)}'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('$kEverythingElse, ${formatRupees(50000)}'),
        findsOneWidget,
      );
      handle.dispose();
      await drain(tester);
    });

    testWidgets('Stack rows meet the tap target guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      final colors = AppTheme.dark.extension<StaxColors>()!;
      await pump(
        tester,
        Scaffold(
          body: CategoryStack(
            slabs: stackSlabs([
              for (final e in _spend.entries) _cs(e.key, e.value),
            ], colors),
            budget: 5000000,
            currency: defaultCurrency,
          ),
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
      await drain(tester);
    });

    testWidgets('no overflow at 1.3x text', (tester) async {
      await pump(tester, const HomeScreen(), scale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.byType(CategoryLegendRow), findsNWidgets(7));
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
