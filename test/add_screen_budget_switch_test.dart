import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

/// The "Count toward budget" switch: on by default, off keeps a one-off out of
/// the budget figures, and it never outlives the entry it was set for.
void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  final row = find.byKey(const ValueKey('add-count-toward-budget'));

  Future<void> pumpAdd(WidgetTester tester, {Transaction? editing}) async {
    // Tall, so every row of the form is built.
    tester.view.physicalSize = const Size(1080, 7200);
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
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AddScreen(editing: editing),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester, {bool another = false}) async {
    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '10',
    );
    await tester.tap(
      find.byKey(
        ValueKey(another ? 'add-save-and-add-another-btn' : 'add-save-btn'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<Transaction> saved() async => (await db.transactionRepository.getAll())
      .firstWhere((t) => t.amountPaise == 1000);

  Switch theSwitch(WidgetTester tester) => tester.widget<Switch>(
    find.descendant(of: row, matching: find.byType(Switch)),
  );

  testWidgets('starts on, and an untouched save counts toward the budget', (
    tester,
  ) async {
    await pumpAdd(tester);

    expect(theSwitch(tester).value, isTrue);
    expect(find.text('Kept out of budget figures'), findsNothing);

    await save(tester);
    expect((await saved()).excludeFromBudget, isFalse);
    await drain(tester);
  });

  testWidgets('turned off, the entry is saved outside the budget', (
    tester,
  ) async {
    await pumpAdd(tester);
    await tester.tap(row);
    await tester.pump();

    expect(theSwitch(tester).value, isFalse);
    expect(find.text('Kept out of budget figures'), findsOneWidget);

    await save(tester);
    expect((await saved()).excludeFromBudget, isTrue);
    await drain(tester);
  });

  testWidgets('editing an entry kept outside the budget shows it off', (
    tester,
  ) async {
    final food = (await db.categoryRepository.getAll()).first.id;
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 1000,
        type: TransactionType.expense,
        categoryId: food,
        occurredAt: DateTime(2026, 7, 1),
        excludeFromBudget: const Value(true),
      ),
    );
    await pumpAdd(tester, editing: await saved());

    expect(theSwitch(tester).value, isFalse);

    // Saved again untouched, it stays outside.
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect((await saved()).excludeFromBudget, isTrue);
    await drain(tester);
  });

  Future<void> seedAndEdit(
    WidgetTester tester, {
    required bool excluded,
  }) async {
    final food = (await db.categoryRepository.getAll()).first.id;
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 1000,
        type: TransactionType.expense,
        categoryId: food,
        occurredAt: DateTime(2026, 7, 1),
        excludeFromBudget: Value(excluded),
      ),
    );
    await pumpAdd(tester, editing: await saved());
  }

  testWidgets('switching an outside-budget entry back on counts it again', (
    tester,
  ) async {
    await seedAndEdit(tester, excluded: true);
    await tester.tap(row);
    await tester.pump();
    expect(theSwitch(tester).value, isTrue);

    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect((await saved()).excludeFromBudget, isFalse);
    await drain(tester);
  });

  testWidgets('switching a counted entry off keeps it out of the budget', (
    tester,
  ) async {
    await seedAndEdit(tester, excluded: false);
    expect(theSwitch(tester).value, isTrue);
    await tester.tap(row);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect((await saved()).excludeFromBudget, isTrue);
    await drain(tester);
  });

  testWidgets('Save & add another puts it back on for the next entry', (
    tester,
  ) async {
    await pumpAdd(tester);
    await tester.tap(row);
    await tester.pump();
    expect(theSwitch(tester).value, isFalse);

    await save(tester, another: true);

    expect((await saved()).excludeFromBudget, isTrue);
    expect(theSwitch(tester).value, isTrue);
    await drain(tester);
  });

  testWidgets('an income has no switch and is never kept outside', (
    tester,
  ) async {
    await pumpAdd(tester);
    await tester.tap(row);
    await tester.pump();

    await tester.tap(find.text('Income'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(row, findsNothing);

    await save(tester);
    final income = await saved();
    expect(income.type, TransactionType.income);
    expect(income.excludeFromBudget, isFalse);
    await drain(tester);
  });
}
