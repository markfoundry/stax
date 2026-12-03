import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/budgets/budgets_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    appNow = () => DateTime(2026, 11, 15, 10);
    db = openTestDatabase(seed: true);
    // Set in September, carried into November.
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 5000000,
        periodStart: DateTime(2026, 9),
      ),
    );
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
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

  Future<void> openEdit(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('editing in November leaves September\'s cap as it was', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openEdit(tester);
    await tester.enterText(find.byType(TextField).first, '80000');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      (await db.budgetRepository.budgetVsSpentForMonth(
        2026,
        10,
      )).single.budgetedPaise,
      5000000,
    );
    expect(
      (await db.budgetRepository.budgetVsSpentForMonth(
        2026,
        11,
      )).single.budgetedPaise,
      8000000,
    );
    await drain(tester);
  });

  testWidgets('removing in November leaves September and October intact', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openEdit(tester);
    await tester.tap(find.text('Remove budget'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('No overall budget yet'), findsOneWidget);
    for (final m in [9, 10]) {
      final past = await db.budgetRepository.budgetVsSpentForMonth(2026, m);
      expect(past.single.budgetedPaise, 5000000, reason: 'month $m');
    }
    expect(await db.budgetRepository.budgetVsSpentForMonth(2026, 11), isEmpty);
    await drain(tester);
  });

  testWidgets('"days to go" moves at midnight', (tester) async {
    appNow = () => DateTime(2026, 11, 15, 23, 59, 59);
    await pumpScreen(tester);
    expect(find.textContaining('16 days to go'), findsOneWidget);

    appNow = () => DateTime(2026, 11, 16);
    ProviderScope.containerOf(
      tester.element(find.byType(BudgetsScreen)),
    ).read(todayProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('15 days to go'), findsOneWidget);
    await drain(tester);
  });
}
