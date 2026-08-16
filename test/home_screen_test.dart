// First widget test for HomeScreen - the app's default screen and, at ~950
// lines, previously the largest file in the project with no test coverage
// at all.
//
// Focused on the hero card's budget summary, where the over-budget state
// used to be invisible: `progress` was clamped to 1.0 and the caption was
// rendered from the clamped value, so 250% of budget read "100% of ₹60,000"
// - identical to landing exactly on budget, with no red anywhere.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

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

  tearDown(() => db.close());

  Future<void> pumpHome(WidgetTester tester) async {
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
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Drift's watch() streams stay open indefinitely, so pumpAndSettle right
  /// after pumpWidget would hang - safe once the tree is torn down, to drain
  /// the one-shot cleanup timers each subscription schedules on cancel.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  /// A spend and an overall budget inside the month Home is showing.
  Future<void> seed({required int spentPaise, required int budgetPaise}) async {
    final now = DateTime.now();
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: budgetPaise,
        periodStart: DateTime(now.year, now.month),
      ),
    );
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: spentPaise,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: DateTime(now.year, now.month, 2, 12),
      ),
    );
  }

  testWidgets('reports the true percentage when over budget', (tester) async {
    // 150,000 spent against a 60,000 budget = 250%.
    await seed(spentPaise: 15000000, budgetPaise: 6000000);
    await pumpHome(tester);

    // Scoped to the hero caption's "N% of <budget>" shape - a bare "100%"
    // also appears in the category donut, where a lone category legitimately
    // is 100% of spend.
    expect(find.textContaining('250% of'), findsOneWidget);
    expect(
      find.textContaining('100% of'),
      findsNothing,
      reason: 'the clamped ring value must not be reported as the figure',
    );

    await drainPendingTimers(tester);
  });

  testWidgets('shows how far over budget the user is', (tester) async {
    await seed(spentPaise: 15000000, budgetPaise: 6000000);
    await pumpHome(tester);

    expect(find.textContaining('over'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('exactly on budget reads 100% with no over-budget line', (
    tester,
  ) async {
    await seed(spentPaise: 6000000, budgetPaise: 6000000);
    await pumpHome(tester);

    expect(find.textContaining('100% of'), findsOneWidget);
    expect(find.textContaining('over'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('under budget reports its own percentage', (tester) async {
    await seed(spentPaise: 3000000, budgetPaise: 6000000);
    await pumpHome(tester);

    expect(find.textContaining('50% of'), findsOneWidget);
    expect(find.textContaining('over'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('says so when no budget is set', (tester) async {
    await pumpHome(tester);

    expect(find.text('No budget set'), findsOneWidget);

    await drainPendingTimers(tester);
  });
}
