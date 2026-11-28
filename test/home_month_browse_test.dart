// Home while browsing months: the month switcher, the closed-month summary
// that replaces "left to spend" and the pace wording, the greeting, the
// scrolling header, the collapsed goals row and the signed Recent tiles.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/goals/goals_screen.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;

  const prev = ValueKey('month-switcher-prev');
  const thisMonth = ValueKey('month-switcher-this-month');

  setUp(() async {
    appNow = () => DateTime(2026, 11, 15, 9, 30);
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

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> budget(int paise, int year, int month) =>
      db.budgetRepository.setForMonth(
        categoryId: null,
        year: year,
        month: month,
        amountPaise: paise,
      );

  Future<void> tx(
    int paise,
    DateTime at, {
    TransactionType type = TransactionType.expense,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: type,
      categoryId: foodId,
      occurredAt: at,
    ),
  );

  Future<ProviderContainer> pumpHome(
    WidgetTester tester, {
    Size size = const Size(1080, 9000),
    VoidCallback? onOpenBudgets,
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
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
    // The month bounds read is real async drift work.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    return ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  /// Wording that only makes sense while a month is still being spent.
  void expectNoLiveMonthWording() {
    expect(find.text('Left to spend'), findsNothing);
    expect(find.textContaining('/day'), findsNothing);
    expect(find.textContaining('days left'), findsNothing);
    expect(find.textContaining('day left'), findsNothing);
    expect(find.textContaining('pace'), findsNothing);
    expect(find.text('On track'), findsNothing);
    expect(
      find.byKey(const ValueKey('home-hero-set-budget-btn')),
      findsNothing,
    );
  }

  group('the live month', () {
    testWidgets('says how it is going in plain words', (tester) async {
      await budget(5000000, 2026, 10);
      await tx(4120000, DateTime(2026, 10, 10));
      await tx(1000000, DateTime(2026, 11, 3));
      await pumpHome(tester);

      expect(find.text('Left to spend'), findsOneWidget);
      expect(find.text(formatRupees(4000000)), findsOneWidget);
      expect(find.text('On track'), findsOneWidget);
      expect(find.text('Over pace'), findsNothing);
      // Day 15 of 30 leaves 16 days, counting today.
      expect(
        find.text('${formatRupees(4000000 ~/ 16)}/day for 16 days left'),
        findsOneWidget,
      );
      expect(find.byKey(thisMonth), findsNothing);
      await drain(tester);
    });

    testWidgets('spending ahead of the calendar reads Over pace', (
      tester,
    ) async {
      await budget(5000000, 2026, 10);
      await tx(3500000, DateTime(2026, 11, 3));
      await pumpHome(tester);

      expect(find.text('Over pace'), findsOneWidget);
      expect(find.text('On track'), findsNothing);
      expect(find.textContaining('/day for 16 days left'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the ring speaks the status in words', (tester) async {
      final handle = tester.ensureSemantics();
      await budget(5000000, 2026, 10);
      await tx(1000000, DateTime(2026, 11, 3));
      await pumpHome(tester);

      expect(
        find.bySemanticsLabel(
          '${formatRupees(4000000)} left of ${formatRupees(5000000)}, on track',
        ),
        findsOneWidget,
      );
      handle.dispose();
      await drain(tester);
    });
  });

  group('a closed month', () {
    testWidgets('summarises spend against the budget, no live wording', (
      tester,
    ) async {
      await budget(5000000, 2026, 10);
      await tx(4120000, DateTime(2026, 10, 10));
      await tx(1000000, DateTime(2026, 11, 3));
      final c = await pumpHome(tester);

      await tap(tester, find.byKey(prev));

      expect(c.read(selectedMonthProvider), (year: 2026, month: 10));
      expect(find.text('October'), findsOneWidget);
      expect(find.text('Spent in October'), findsOneWidget);
      expect(find.text(formatRupees(4120000)), findsWidgets);
      expect(find.text('of ${formatRupees(5000000)} budget'), findsOneWidget);
      expect(find.text('Under by ${formatRupees(880000)}'), findsOneWidget);
      expectNoLiveMonthWording();
      await drain(tester);
    });

    testWidgets('over budget says by how much', (tester) async {
      await budget(5000000, 2026, 10);
      await tx(5210000, DateTime(2026, 10, 10));
      await pumpHome(tester);

      await tap(tester, find.byKey(prev));

      expect(find.text('Over by ${formatRupees(210000)}'), findsOneWidget);
      expect(find.text('of ${formatRupees(5000000)} budget'), findsOneWidget);
      expectNoLiveMonthWording();
      await drain(tester);
    });

    testWidgets('spending exactly the budget is on budget', (tester) async {
      await budget(5000000, 2026, 10);
      await tx(5000000, DateTime(2026, 10, 10));
      await pumpHome(tester);

      await tap(tester, find.byKey(prev));

      expect(find.text('On budget'), findsOneWidget);
      expect(find.textContaining('Over by'), findsNothing);
      expectNoLiveMonthWording();
      await drain(tester);
    });

    testWidgets('a month with no budget says so and offers no Set budget', (
      tester,
    ) async {
      await tx(150000, DateTime(2026, 10, 10));
      await tx(1000000, DateTime(2026, 11, 3));
      await pumpHome(tester, onOpenBudgets: () {});
      expect(
        find.byKey(const ValueKey('home-hero-set-budget-btn')),
        findsOneWidget,
        reason: 'the live month still offers it',
      );

      await tap(tester, find.byKey(prev));

      expect(find.text('Spent in October'), findsOneWidget);
      expect(find.text('No budget set for October'), findsOneWidget);
      expectNoLiveMonthWording();
      await drain(tester);
    });

    testWidgets('an empty month reads No spending in it, not "this month"', (
      tester,
    ) async {
      await tx(150000, DateTime(2026, 8, 10));
      await pumpHome(tester);
      expect(find.text('No spending yet this month'), findsOneWidget);

      await tap(tester, find.byKey(prev));

      expect(find.text('No spending in October'), findsOneWidget);
      expect(find.text('No spending yet this month'), findsNothing);
      await drain(tester);
    });

    testWidgets('This month brings the live wording back', (tester) async {
      await budget(5000000, 2026, 10);
      await tx(4120000, DateTime(2026, 10, 10));
      final c = await pumpHome(tester);
      await tap(tester, find.byKey(prev));
      expect(find.text('Left to spend'), findsNothing);

      await tap(tester, find.byKey(thisMonth));

      expect(c.read(selectedMonthProvider), (year: 2026, month: 11));
      expect(find.text('Left to spend'), findsOneWidget);
      expect(find.byKey(thisMonth), findsNothing);
      await drain(tester);
    });

    testWidgets('the rollover drops a browsed month for the new one', (
      tester,
    ) async {
      await budget(5000000, 2026, 10);
      await tx(4120000, DateTime(2026, 10, 10));
      final c = await pumpHome(tester);
      await tap(tester, find.byKey(prev));
      expect(find.text('Spent in October'), findsOneWidget);

      appNow = () => DateTime(2026, 12, 1, 0, 0, 5);
      c.read(currentMonthProvider.notifier).syncToNow();
      c.read(todayProvider.notifier).syncToNow();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('December'), findsOneWidget);
      expect(find.text('Left to spend'), findsOneWidget);
      expect(find.text('Spent in October'), findsNothing);
      await drain(tester);
    });
  });

  testWidgets('the light theme renders live and closed months', (tester) async {
    await budget(5000000, 2026, 10);
    await tx(4120000, DateTime(2026, 10, 10));
    await tx(1000000, DateTime(2026, 11, 3));
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('On track'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(tester, find.byKey(prev));
    expect(find.text('Under by ${formatRupees(880000)}'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await drain(tester);
  });

  group('large text on a narrow phone', () {
    for (final scale in [1.3, 2.0]) {
      testWidgets('the switcher and hero fit at ${scale}x', (tester) async {
        await budget(5000000, 2025, 9);
        await tx(4120000, DateTime(2025, 9, 10));
        await tx(1000000, DateTime(2026, 11, 3));
        final c = await pumpHome(tester, scale: scale);
        expect(tester.takeException(), isNull);

        // A far-back month: the longest label plus the This month pill.
        c.read(selectedMonthProvider.notifier).select((year: 2025, month: 9));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        expect(find.text('September 2025'), findsOneWidget);
        expect(find.byKey(thisMonth), findsOneWidget);
        expect(find.text('Spent in September'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await drain(tester);
      });
    }
  });

  group('the header', () {
    testWidgets('greets by time of day when no name is set', (tester) async {
      await pumpHome(tester);

      expect(find.text('Good morning'), findsOneWidget);
      expect(find.text('Hi there'), findsNothing);
      await drain(tester);
    });

    testWidgets('follows the clock to afternoon and evening', (tester) async {
      appNow = () => DateTime(2026, 11, 15, 14);
      await pumpHome(tester);
      expect(find.text('Good afternoon'), findsOneWidget);
      await drain(tester);

      appNow = () => DateTime(2026, 11, 15, 21);
      await pumpHome(tester);
      expect(find.text('Good evening'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('keeps "Hi, name" once a name is set', (tester) async {
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(displayName: Value('Asha')),
      );
      await pumpHome(tester);

      expect(find.text('Hi, Asha'), findsOneWidget);
      expect(find.text('Good morning'), findsNothing);
      await drain(tester);
    });

    testWidgets('scrolls away with the content instead of staying pinned', (
      tester,
    ) async {
      for (var i = 0; i < 12; i++) {
        await tx(1000 + i, DateTime(2026, 11, 3));
      }
      await pumpHome(tester, size: const Size(1080, 1920));
      final greeting = find.text('Good morning');
      expect(tester.getTopLeft(greeting).dy, greaterThan(0));

      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pump();

      // Gone: either unbuilt (far off screen) or above the top edge.
      final offscreen =
          greeting.evaluate().isEmpty || tester.getBottomLeft(greeting).dy < 0;
      expect(offscreen, isTrue);
      await drain(tester);
    });

    testWidgets('profile avatar and settings keep 48dp targets', (
      tester,
    ) async {
      await pumpHome(tester);

      final avatar = tester.getSize(
        find
            .ancestor(
              of: find.byKey(const ValueKey('home-profile-avatar')),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(avatar.width, greaterThanOrEqualTo(48));
      expect(avatar.height, greaterThanOrEqualTo(48));
      await drain(tester);
    });
  });

  group('savings goals', () {
    testWidgets('collapse to one line until a goal exists', (tester) async {
      await pumpHome(tester);

      final row = find.byKey(const ValueKey('home-goals-start-row'));
      expect(row, findsOneWidget);
      expect(find.textContaining('Start one'), findsOneWidget);
      expect(find.text('No savings goals yet'), findsNothing);
      expect(find.byKey(const ValueKey('home-goals-card')), findsNothing);
      expect(tester.getSize(row).height, lessThan(64));
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      // Only the one goals heading: the section header is gone too.
      expect(find.text('Savings goals'), findsNothing);
      expect(find.textContaining('Savings goals'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the row opens the goals screen', (tester) async {
      await pumpHome(tester);

      await tap(tester, find.byKey(const ValueKey('home-goals-start-row')));

      expect(find.byType(GoalsScreen), findsOneWidget);
      await drain(tester);
    });

    testWidgets('speaks as a button', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHome(tester);

      expect(find.bySemanticsLabel('Savings goals, start one'), findsOneWidget);
      handle.dispose();
      await drain(tester);
    });

    testWidgets('with a goal the full section is back, unchanged', (
      tester,
    ) async {
      await db.savingsGoalRepository.create(
        SavingsGoalsCompanion.insert(
          name: 'Trip',
          targetPaise: 1000000,
          savedPaise: const Value(250000),
          color: '#4FD1B5',
          icon: 'flight',
        ),
      );
      await pumpHome(tester);

      expect(find.byKey(const ValueKey('home-goals-card')), findsOneWidget);
      expect(find.text('1 savings goal'), findsOneWidget);
      expect(find.text('Savings goals'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-goals-start-row')), findsNothing);
      await drain(tester);
    });
  });

  group('recent tiles', () {
    testWidgets('carry the same sign as Activity rows', (tester) async {
      await tx(156000, DateTime(2026, 11, 14));
      await tx(9500000, DateTime(2026, 11, 13), type: TransactionType.income);
      await pumpHome(tester);

      expect(find.text('−₹1,560'), findsOneWidget);
      expect(find.text('+₹95,000'), findsOneWidget);
      // The hero's Spent figure is unsigned; the tiles must not be.
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.text('₹1,560'),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
      await drain(tester);
    });
  });
}
