// Budgets while browsing months: a closed month is a read-only summary with
// none of the wording that only fits the month being lived, and the live
// month is unchanged.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/budgets/budgets_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late int transportId;

  const prev = ValueKey('month-switcher-prev');
  const thisMonth = ValueKey('month-switcher-this-month');

  Future<void> tx(int categoryId, int paise, DateTime at) =>
      db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: paise,
          type: TransactionType.expense,
          categoryId: categoryId,
          occurredAt: at,
        ),
      );

  setUp(() async {
    appNow = () => DateTime(2026, 11, 15, 10);
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    foodId = categories[0].id;
    transportId = categories[1].id;
    // Set in October, carried into November.
    await db.budgetRepository.setForMonth(
      categoryId: null,
      year: 2026,
      month: 10,
      amountPaise: 5000000,
    );
    await db.budgetRepository.setForMonth(
      categoryId: foodId,
      year: 2026,
      month: 10,
      amountPaise: 1000000,
    );
    await db.budgetRepository.setForMonth(
      categoryId: transportId,
      year: 2026,
      month: 10,
      amountPaise: 500000,
    );
    await tx(foodId, 950000, DateTime(2026, 10, 8));
    await tx(transportId, 100000, DateTime(2026, 10, 9));
    await tx(transportId, 3070000, DateTime(2026, 10, 20));
    await tx(foodId, 200000, DateTime(2026, 11, 2));
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<ProviderContainer> pumpBudgets(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const BudgetsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return ProviderScope.containerOf(
      tester.element(find.byType(BudgetsScreen)),
    );
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  /// Wording that only makes sense while a month is still being spent.
  void expectNoLiveMonthWording() {
    expect(find.textContaining('to go'), findsNothing);
    expect(find.textContaining('left of'), findsNothing);
    expect(find.textContaining(' left'), findsNothing);
    expect(find.textContaining('On track'), findsNothing);
    expect(find.textContaining('watch it'), findsNothing);
    expect(find.textContaining('Close to the limit'), findsNothing);
    expect(find.textContaining('pace'), findsNothing);
  }

  testWidgets('the live month keeps its wording and stays editable', (
    tester,
  ) async {
    await pumpBudgets(tester);

    expect(find.text('November'), findsOneWidget);
    expect(find.textContaining('16 days to go'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.text('+ Add a budget'), findsOneWidget);
    expect(find.byKey(thisMonth), findsNothing);
    await drain(tester);
  });

  testWidgets('a closed month shows spent of budget and how it ended', (
    tester,
  ) async {
    await pumpBudgets(tester);
    await tap(tester, find.byKey(prev));

    expect(find.text('October'), findsOneWidget);
    expect(find.text('Spent in October'), findsOneWidget);
    expect(find.text(formatRupees(4120000)), findsOneWidget);
    expect(find.text('of ${formatRupees(5000000)} budget'), findsOneWidget);
    expect(find.text('Under by ${formatRupees(880000)}'), findsOneWidget);
    expect(find.text('82%'), findsOneWidget);
    expectNoLiveMonthWording();
    await drain(tester);
  });

  testWidgets('category rows speak of under and used, not left and watch it', (
    tester,
  ) async {
    await pumpBudgets(tester);
    await tap(tester, find.byKey(prev));

    // Food 95% of 10,000; Transport 31.7k of 5k is over.
    expect(find.text('95% used'), findsOneWidget);
    expect(find.text('${formatRupees(2670000)} over'), findsOneWidget);
    expectNoLiveMonthWording();
    await drain(tester);
  });

  testWidgets('an over-budget month says by how much', (tester) async {
    await tx(foodId, 1500000, DateTime(2026, 10, 25));
    await pumpBudgets(tester);
    await tap(tester, find.byKey(prev));

    expect(find.text('Over by ${formatRupees(620000)}'), findsOneWidget);
    expectNoLiveMonthWording();
    await drain(tester);
  });

  testWidgets('a closed month is read-only', (tester) async {
    await pumpBudgets(tester);
    await tap(tester, find.byKey(prev));
    final before = (await db.budgetRepository.getAll()).length;

    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.text('+ Add a budget'), findsNothing);
    expect(find.textContaining('read-only'), findsOneWidget);

    await tap(tester, find.text('Spent in October'));
    await tap(tester, find.text('95% used'));

    expect(find.text('Edit overall budget'), findsNothing);
    expect(find.text('Save changes'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(await db.budgetRepository.getAll(), hasLength(before));
    await drain(tester);
  });

  testWidgets('a closed month with no budget says so and offers no setup', (
    tester,
  ) async {
    await tx(foodId, 100000, DateTime(2026, 8, 3));
    await pumpBudgets(tester);
    await tap(tester, find.byKey(prev));
    await tap(tester, find.byKey(prev));
    await tap(tester, find.byKey(prev));

    expect(find.text('August'), findsOneWidget);
    expect(find.text('No overall budget in August'), findsOneWidget);
    expect(find.text('Past months are read-only'), findsOneWidget);
    expect(find.text('Set a monthly cap to track total spend'), findsNothing);
    await tap(tester, find.text('No overall budget in August'));
    expect(find.text('Set overall budget'), findsNothing);
    await drain(tester);
  });

  testWidgets('This month brings the live card and editing back', (
    tester,
  ) async {
    final c = await pumpBudgets(tester);
    await tap(tester, find.byKey(prev));
    expect(find.byIcon(Icons.edit_outlined), findsNothing);

    await tap(tester, find.byKey(thisMonth));

    expect(c.read(selectedMonthProvider), (year: 2026, month: 11));
    expect(find.textContaining('days to go'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    await drain(tester);
  });

  testWidgets('Suggest budgets is only offered for the live month', (
    tester,
  ) async {
    const suggest = ValueKey('budgets-suggest-btn');
    await pumpBudgets(tester);
    expect(find.byKey(suggest), findsOneWidget);

    await tap(tester, find.byKey(prev));
    expect(find.byKey(suggest), findsNothing);

    await tap(tester, find.byKey(thisMonth));
    expect(find.byKey(suggest), findsOneWidget);
    await drain(tester);
  });
}
