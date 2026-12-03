// Saving a new entry while Home/Budgets are parked on an earlier month moves
// the selected month to the entry's month, so the save is visible.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  Future<ProviderContainer> pumpAdd(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const AddScreen())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    // Keep the bounds stream alive so the earlier month is selectable.
    container.listen(monthBoundsProvider, (_, _) {});
    await tester.pump(const Duration(milliseconds: 300));
    return container;
  }

  testWidgets('a new entry pulls the selected month back to its own month', (
    tester,
  ) async {
    final now = DateTime.now();
    final earlier = DateTime(now.year, now.month - 1, 10, 12);
    final category = (await db.categoryRepository.getAll()).first;
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 10000,
        type: TransactionType.expense,
        categoryId: category.id,
        occurredAt: earlier,
        payee: const Value('old'),
      ),
    );

    final container = await pumpAdd(tester);
    final previous = (year: earlier.year, month: earlier.month);
    container.read(selectedMonthProvider.notifier).select(previous);
    expect(container.read(selectedMonthProvider), previous);

    await tester.tap(find.text('open'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.byKey(const ValueKey('add-pad-key-5')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(container.read(selectedMonthProvider), (
      year: now.year,
      month: now.month,
    ));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
