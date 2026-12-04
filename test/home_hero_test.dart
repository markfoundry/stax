import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/ui/utils/pace.dart';

import 'test_utils.dart';

void main() {
  group('computePace', () {
    // November 2026 has 30 days; noon on the 16th is exactly halfway.
    final mid = DateTime(2026, 11, 16, 0);

    Pace at(int spent, {DateTime? now, int month = 11}) => computePace(
      spent: spent,
      budget: 100000,
      year: 2026,
      month: month,
      now: now ?? mid,
    );

    test('under pace: left, per day and points under', () {
      final p = at(30000);
      expect(p.elapsed, closeTo(0.5, 1e-9));
      expect(p.left, 70000);
      expect(p.daysLeft, 15);
      expect(p.perDay, 70000 ~/ 15);
      expect(p.points, 20);
      expect(p.state, PaceState.under);
    });

    test('ahead of pace once spend passes the elapsed share', () {
      final p = at(62000);
      expect(p.points, -12);
      expect(p.state, PaceState.ahead);
    });

    test('over budget wins over pace and has no per-day allowance', () {
      final p = at(150000);
      expect(p.left, -50000);
      expect(p.perDay, 0);
      expect(p.state, PaceState.over);
    });

    test('last day counts itself as the one day left', () {
      final p = at(10000, now: DateTime(2026, 11, 30, 9));
      expect(p.daysLeft, 1);
      expect(p.perDay, 90000);
    });

    test('last day of a 31-day month has one day left', () {
      final p = at(10000, month: 12, now: DateTime(2026, 12, 31, 9));
      expect(p.daysLeft, 1);
      expect(p.perDay, 90000);
    });

    // Europe's DST starts on 2030-03-31 (a 23h day); run under
    // TZ=Europe/Berlin to exercise it. The old end-minus-24h math gave 0.
    test('last day stays one day left on a DST month end', () {
      final p = computePace(
        spent: 10000,
        budget: 100000,
        year: 2030,
        month: 3,
        now: DateTime(2030, 3, 31, 9),
      );
      expect(p.daysLeft, 1);
      expect(p.perDay, 90000);
    });

    test('other months have no tick, days or points', () {
      final p = at(30000, month: 10);
      expect(p.elapsed, isNull);
      expect(p.daysLeft, isNull);
      expect(p.points, isNull);
      expect(p.state, PaceState.under);
    });
  });

  group('Home hero', () {
    late AppDatabase db;
    late int foodId;

    setUp(() async {
      db = openTestDatabase();
      foodId = await db.categoryRepository.create(
        CategoriesCompanion.insert(
          name: 'Food',
          color: '#FF7043',
          icon: 'restaurant',
          kind: CategoryKind.expense,
        ),
      );
    });

    tearDown(() => db.close());

    Future<void> seed({
      required int spent,
      int? budget,
      // Spent on top of [spent], kept outside the budget.
      int outside = 0,
    }) async {
      final now = DateTime.now();
      if (budget != null) {
        await db.budgetRepository.create(
          BudgetsCompanion.insert(
            amountPaise: budget,
            periodStart: DateTime(now.year, now.month),
          ),
        );
      }
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: spent,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(now.year, now.month, 1, 0, 1),
        ),
      );
      if (outside > 0) {
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: outside,
            type: TransactionType.expense,
            categoryId: foodId,
            occurredAt: DateTime(now.year, now.month, 1, 0, 2),
            excludeFromBudget: const Value(true),
          ),
        );
      }
    }

    Future<void> pumpHome(
      WidgetTester tester, {
      double scale = 1,
      VoidCallback? onOpenBudgets,
    }) async {
      // A 360dp-wide phone; tall so the whole list builds.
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
            home: HomeScreen(onOpenBudgets: onOpenBudgets),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> drain(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    testWidgets('leads with Left to spend, once, plus a pace sentence', (
      tester,
    ) async {
      await seed(spent: 2250000, budget: 6000000);
      await pumpHome(tester);

      expect(find.text('Left to spend'), findsOneWidget);
      expect(find.text(formatRupees(3750000)), findsOneWidget);
      // Real clock: where the month stands decides which, so accept either.
      expect(
        find.textContaining(RegExp(r'^(On track|Over pace)$')),
        findsOneWidget,
      );
      expect(find.textContaining('/day for'), findsOneWidget);
      expect(find.text('Safe/day'), findsNothing);
      expect(find.text('Days left'), findsNothing);
      expect(find.text('Spent'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('ring speaks left, budget and pace', (tester) async {
      final handle = tester.ensureSemantics();
      await seed(spent: 2250000, budget: 6000000);
      await pumpHome(tester);

      expect(
        find.bySemanticsLabel(
          RegExp(
            '^${RegExp.escape(formatRupees(3750000))} left of '
            '${RegExp.escape(formatRupees(6000000))}, '
            r'(on track|over pace)$',
          ),
        ),
        findsOneWidget,
      );

      handle.dispose();
      await drain(tester);
    });

    testWidgets('no overflow at 1.3x text with a lakh-sized month', (
      tester,
    ) async {
      await seed(spent: 99999900, budget: 150000000);
      await pumpHome(tester, scale: 1.3);

      expect(tester.takeException(), isNull);
      expect(find.text('Left to spend'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('an entry kept outside the budget leaves left, not Spent', (
      tester,
    ) async {
      // 22,500 counted + 10,000 outside, against a 60,000 budget.
      await seed(spent: 2250000, budget: 6000000, outside: 1000000);
      await pumpHome(tester);

      // Left ignores the 10,000: 60,000 - 22,500, not 60,000 - 32,500.
      expect(find.text(formatRupees(3750000)), findsOneWidget);
      expect(find.text(formatRupees(2750000)), findsNothing);
      // Spent is everything that went out, and says what is outside. (The
      // same total also appears in the breakdown, so look inside Spent's own
      // figure.)
      final spentFigure = find.ancestor(
        of: find.text('Spent'),
        matching: find.byType(Column),
      );
      expect(
        find.descendant(
          of: spentFigure.first,
          matching: find.text(formatRupees(3250000)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: spentFigure.first,
          matching: find.text('${formatRupees(1000000)} outside budget'),
        ),
        findsOneWidget,
      );
      // The extra line under Spent must not push Income out of line.
      expect(
        tester.getTopLeft(find.text('Income')).dy,
        tester.getTopLeft(find.text('Spent')).dy,
      );

      await drain(tester);
    });

    testWidgets('pace and ring read the counted spend, not the total', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      // 22,500 counted; 50,000 outside would put the total (72,500) over the
      // 60,000 budget if anything still read it.
      await seed(spent: 2250000, budget: 6000000, outside: 5000000);
      await pumpHome(tester);

      expect(find.text('Budget used up'), findsNothing);
      expect(find.textContaining('/day for'), findsOneWidget);
      expect(find.text(formatRupees(3750000)), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(
            '^${RegExp.escape(formatRupees(3750000))} left of '
            '${RegExp.escape(formatRupees(6000000))}, '
            r'(on track|over pace)$',
          ),
        ),
        findsOneWidget,
      );

      handle.dispose();
      await drain(tester);
    });

    testWidgets('nothing outside the budget, no outside line', (tester) async {
      await seed(spent: 2250000, budget: 6000000);
      await pumpHome(tester);

      expect(find.textContaining('outside budget'), findsNothing);

      await drain(tester);
    });

    testWidgets('no budget offers Set budget instead of a pace', (
      tester,
    ) async {
      var opened = false;
      await seed(spent: 120000);
      await pumpHome(tester, onOpenBudgets: () => opened = true);

      expect(find.text('Spent this month'), findsOneWidget);
      expect(find.textContaining('pace'), findsNothing);
      expect(find.text('On track'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('home-hero-set-budget-btn')));
      expect(opened, isTrue);

      await drain(tester);
    });
  });
}
