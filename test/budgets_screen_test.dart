// Dedicated widget test verifying the existing Budgets create -> edit ->
// delete loop (BudgetFormSheet) actually works end to end, per the task's
// "verify the loop is obvious" requirement - the UI for this already existed
// going in, so this is confirmation rather than new wiring.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/budgets/budgets_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  Future<void> pumpBudgetsScreen(WidgetTester tester) async {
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
  }

  /// Drift's watch() streams stay open indefinitely, so pumpAndSettle right
  /// after pumpWidget would hang forever - but it's safe (and required, per
  /// widget_test.dart) once the tree is torn down at the end of a test, to
  /// drain the one-shot cleanup timers each subscription schedules on cancel.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('create -> edit -> delete the overall budget end to end', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpBudgetsScreen(tester);

    // Create: tap the empty overall-budget card, fill an amount, save.
    expect(find.text('No overall budget yet'), findsOneWidget);
    await tester.tap(find.text('No overall budget yet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Set overall budget'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '50000');
    await tester.tap(find.text('Add budget'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    var budgets = await db.budgetRepository.getAll();
    expect(budgets, hasLength(1));
    expect(budgets.single.amountPaise, 5000000);

    // Edit: tap the now-populated overall card, change the amount, save.
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit overall budget'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '75000');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    budgets = await db.budgetRepository.getAll();
    expect(budgets, hasLength(1));
    expect(budgets.single.amountPaise, 7500000);

    // Delete: reopen and remove it.
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Remove budget'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await db.budgetRepository.getAll(), isEmpty);
    expect(find.text('No overall budget yet'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('opening a 1,999.50 budget and saving it unchanged keeps the '
      'paise', (tester) async {
    db = openTestDatabase(seed: true);
    final now = DateTime.now();
    await db.budgetRepository.setForMonth(
      categoryId: null,
      year: now.year,
      month: now.month,
      amountPaise: 199950,
    );
    await pumpBudgetsScreen(tester);

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // It used to open as "2000" and be saved as 2,000.00.
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '1999.5',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect((await db.budgetRepository.getAll()).single.amountPaise, 199950);
    await drainPendingTimers(tester);
  });

  testWidgets('over budget reads as crit icon plus "X over" words', (
    tester,
  ) async {
    db = openTestDatabase();
    final now = DateTime.now();
    final foodId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Food',
        color: '#FF7043',
        icon: 'restaurant',
        kind: CategoryKind.expense,
      ),
    );
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 100000,
        periodStart: DateTime(now.year, now.month),
      ),
    );
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 150000,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: DateTime(now.year, now.month, 1, 0, 1),
      ),
    );

    await pumpBudgetsScreen(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('${formatRupees(50000)} over'), findsOneWidget);
    expect(find.text('Budget used up'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    await drainPendingTimers(tester);
  });
}
