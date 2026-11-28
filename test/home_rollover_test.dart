import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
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

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> budget(int paise, DateTime from) =>
      db.budgetRepository.setForMonth(
        categoryId: null,
        year: from.year,
        month: from.month,
        amountPaise: paise,
      );

  Future<void> spend(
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

  Future<ProviderContainer> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const HomeScreen()),
      ),
    );
    await tester.pump();
    // Let the ring's entrance sweep finish: a still-running animation
    // rebuilds the hero every frame and would hide a missing rebuild trigger.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    return ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
  }

  Future<void> clockMoves(
    WidgetTester tester,
    ProviderContainer c,
    DateTime to,
  ) async {
    appNow = () => to;
    c.read(currentMonthProvider.notifier).syncToNow();
    c.read(todayProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('days left drops at midnight inside a month', (tester) async {
    appNow = () => DateTime(2026, 11, 15, 23, 59, 59);
    await budget(3000000, DateTime(2026, 11));
    await spend(1000000, DateTime(2026, 11, 3));
    final c = await pumpHome(tester);
    expect(find.textContaining('/day for 16 days left'), findsOneWidget);

    await clockMoves(tester, c, DateTime(2026, 11, 16));
    expect(find.textContaining('/day for 15 days left'), findsOneWidget);
    await drain(tester);
  });

  testWidgets('the last day has one day left, never zero', (tester) async {
    appNow = () => DateTime(2026, 11, 30, 23, 59, 59);
    await budget(3000000, DateTime(2026, 11));
    await spend(1000000, DateTime(2026, 11, 3));
    await pumpHome(tester);
    expect(find.text(formatRupees(2000000)), findsWidgets);
    expect(find.textContaining('/day for 1 day left'), findsOneWidget);
    await drain(tester);
  });

  testWidgets('one second later it is December with the budget carried over', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 30, 23, 59, 59);
    await budget(3000000, DateTime(2026, 11));
    await spend(1000000, DateTime(2026, 11, 3));
    final c = await pumpHome(tester);
    expect(find.text('November'), findsOneWidget);

    await clockMoves(tester, c, DateTime(2026, 12, 1));
    expect(find.text('December'), findsOneWidget);
    // Full cap, nothing spent yet, 31 days to spread it over.
    expect(find.text(formatRupees(3000000)), findsWidgets);
    expect(find.textContaining('/day for 31 days left'), findsOneWidget);
    await drain(tester);
  });

  testWidgets('spend on the first instant belongs to the new month', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 12, 1, 0, 0, 1);
    await budget(3000000, DateTime(2026, 11));
    await spend(500000, DateTime(2026, 12));
    await pumpHome(tester);
    expect(find.text(formatRupees(2500000)), findsWidgets);
    await drain(tester);
  });

  testWidgets(
    'over budget on the last day says so and offers no daily allowance',
    (tester) async {
      appNow = () => DateTime(2026, 11, 30, 12);
      await budget(1000000, DateTime(2026, 11));
      await spend(1200000, DateTime(2026, 11, 20));
      await pumpHome(tester);
      expect(find.text('Budget used up'), findsOneWidget);
      expect(find.textContaining('/day for'), findsNothing);
      await drain(tester);
    },
  );

  testWidgets('an income-only month with a budget has the whole cap left', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 10, 12);
    await budget(3000000, DateTime(2026, 11));
    await spend(9000000, DateTime(2026, 11, 1), type: TransactionType.income);
    await pumpHome(tester);
    expect(find.text('Left to spend'), findsOneWidget);
    expect(find.text(formatRupees(3000000)), findsWidgets);
    await drain(tester);
  });

  testWidgets('no budget at all shows spend and the set-budget prompt', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 11, 10, 12);
    await spend(400000, DateTime(2026, 11, 2));
    await pumpHome(tester);
    expect(find.text('Spent this month'), findsOneWidget);
    expect(find.text('No budget set'), findsOneWidget);
    await drain(tester);
  });
}
