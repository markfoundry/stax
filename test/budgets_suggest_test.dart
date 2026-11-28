// Budgets screen: the labelled Edit button, tappable category rows, and the
// Suggest budgets flow (sheet with checkboxes, written for the viewed month).

import 'dart:ui' show CheckedState;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/budgets/budgets_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late Map<String, int> ids;

  setUp(() async {
    db = openTestDatabase(seed: true);
    ids = {for (final c in await db.categoryRepository.getAll()) c.name: c.id};
    appNow = () => DateTime(2026, 11, 28, 12);
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> spend(String category, int rupees, DateTime at) =>
      db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: rupees * 100,
          type: TransactionType.expense,
          categoryId: ids[category]!,
          occurredAt: at,
          payee: const Value('x'),
        ),
      );

  Future<void> budget(String category, int rupees) =>
      db.budgetRepository.setForMonth(
        categoryId: ids[category],
        year: 2026,
        month: 11,
        amountPaise: rupees * 100,
      );

  /// Three complete months of history: Aug, Sep, Oct 2026.
  Future<void> seedHistory() async {
    for (final (month, food, transport, bills) in [
      (8, 12000, 1000, 150),
      (9, 14000, 1200, 150),
      (10, 16000, 1100, 150),
    ]) {
      await spend('Food & Dining', food, DateTime(2026, month, 10));
      await spend('Transport', transport, DateTime(2026, month, 11));
      await spend('Bills', bills, DateTime(2026, month, 12));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> pumpBudgets(WidgetTester tester) async {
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
    await settle(tester);
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  final suggestTile = find.byKey(const ValueKey('budgets-suggest-btn'));

  group('overall budget', () {
    testWidgets('has a labelled Edit button at least 48dp square', (
      tester,
    ) async {
      await budget('Food & Dining', 20000);
      await db.budgetRepository.setForMonth(
        categoryId: null,
        year: 2026,
        month: 11,
        amountPaise: 5000000,
      );
      await pumpBudgets(tester);

      final edit = find.byKey(const ValueKey('budgets-overall-edit-btn'));
      expect(edit, findsOneWidget);
      expect(
        find.descendant(of: edit, matching: find.text('Edit')),
        findsOneWidget,
      );
      final size = tester.getSize(edit);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      await tester.tap(edit);
      await settle(tester);
      expect(find.text('Edit overall budget'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('the Edit button is announced as one control', (tester) async {
      final handle = tester.ensureSemantics();
      await db.budgetRepository.setForMonth(
        categoryId: null,
        year: 2026,
        month: 11,
        amountPaise: 5000000,
      );
      await pumpBudgets(tester);

      final node = tester.getSemantics(
        find.byKey(const ValueKey('budgets-overall-edit-btn')),
      );
      expect(node.label, 'Edit overall budget');
      expect(node.flagsCollection.isButton, isTrue);

      handle.dispose();
      await drain(tester);
    });
  });

  group('category rows', () {
    testWidgets('show a chevron and open the same edit sheet as before', (
      tester,
    ) async {
      await budget('Food & Dining', 20000);
      await pumpBudgets(tester);

      final row = find.byKey(
        ValueKey('budgets-category-row-${ids['Food & Dining']}'),
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );

      await tester.tap(row);
      await settle(tester);
      expect(find.text('Edit budget'), findsOneWidget);
      expect(find.text('Food & Dining'), findsWidgets);
      expect(find.text('Save changes'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('are announced with name, amounts and the edit hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await budget('Food & Dining', 20000);
      await spend('Food & Dining', 4500, DateTime(2026, 11, 3));
      await pumpBudgets(tester);

      final node = tester.getSemantics(
        find.byKey(ValueKey('budgets-category-row-${ids['Food & Dining']}')),
      );
      expect(
        node.label,
        'Food & Dining budget, 4,500 rupees spent of 20,000 rupees',
      );
      expect(node.hint, 'Edit budget');

      handle.dispose();
      await drain(tester);
    });
  });

  group('Suggest budgets entry', () {
    testWidgets('shows in the empty area with no category budgets', (
      tester,
    ) async {
      await pumpBudgets(tester);
      expect(find.text('No category budgets yet'), findsOneWidget);
      expect(suggestTile, findsOneWidget);
      expect(tester.getSize(suggestTile).height, greaterThanOrEqualTo(48));
      await drain(tester);
    });

    testWidgets('shows with one or two category budgets, not with three', (
      tester,
    ) async {
      await budget('Food & Dining', 20000);
      await budget('Transport', 3000);
      await pumpBudgets(tester);
      expect(suggestTile, findsOneWidget);

      await budget('Shopping', 5000);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpBudgets(tester);
      expect(suggestTile, findsNothing);

      await drain(tester);
    });
  });

  group('Suggest budgets sheet', () {
    testWidgets('lists the averages, rounded up, with every box ticked', (
      tester,
    ) async {
      await seedHistory();
      await pumpBudgets(tester);

      await tester.tap(suggestTile);
      await settle(tester);

      expect(find.text('Suggest budgets'), findsWidgets);
      expect(
        find.text(
          'Average monthly spend over your last 3 full months, rounded up to ₹500.',
        ),
        findsOneWidget,
      );
      // Food: (12000 + 14000 + 16000) / 3 = 14,000 exactly. Transport:
      // 3,300 / 3 = 1,100, up to 1,500. Bills: 150 a month is under the floor.
      expect(find.text('₹14,000'), findsOneWidget);
      expect(find.text('avg ₹14,000 a month'), findsOneWidget);
      expect(find.text('₹1,500'), findsOneWidget);
      expect(find.text('avg ₹1,100 a month'), findsOneWidget);
      expect(find.text('Bills'), findsNothing);
      expect(find.text('Add 2 budgets'), findsOneWidget);
      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value),
        [true, true],
      );

      await drain(tester);
    });

    testWidgets('confirming writes the ticked ones for the viewed month', (
      tester,
    ) async {
      await seedHistory();
      await pumpBudgets(tester);
      await tester.tap(suggestTile);
      await settle(tester);

      // Untick Transport.
      await tester.tap(find.byKey(ValueKey('suggest-row-${ids['Transport']}')));
      await settle(tester);
      expect(find.text('Add 1 budget'), findsOneWidget);

      await tester.tap(find.text('Add 1 budget'));
      await settle(tester);

      final rows = await db.budgetRepository.getAll();
      expect(rows, hasLength(1));
      expect(rows.single.categoryId, ids['Food & Dining']);
      expect(rows.single.amountPaise, 1400000);
      expect(rows.single.periodStart, DateTime(2026, 11));

      expect(find.text('Added 1 budget'), findsOneWidget);
      // The sheet closed and the screen now lists the new budget.
      expect(find.text('Suggest budgets'), findsOneWidget); // the tile
      expect(find.text('No category budgets yet'), findsNothing);

      await drain(tester);
    });

    testWidgets('unticking everything disables the button', (tester) async {
      await seedHistory();
      await pumpBudgets(tester);
      await tester.tap(suggestTile);
      await settle(tester);

      for (final name in ['Food & Dining', 'Transport']) {
        await tester.tap(find.byKey(ValueKey('suggest-row-${ids[name]}')));
        await settle(tester);
      }

      expect(find.text('Pick at least one'), findsOneWidget);
      await tester.tap(find.text('Pick at least one'));
      await settle(tester);
      expect(await db.budgetRepository.getAll(), isEmpty);

      await drain(tester);
    });

    testWidgets('skips a category that already has a budget this month', (
      tester,
    ) async {
      await seedHistory();
      await budget('Food & Dining', 9000);
      await pumpBudgets(tester);
      await tester.tap(suggestTile);
      await settle(tester);

      expect(
        find.byKey(ValueKey('suggest-row-${ids['Food & Dining']}')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('suggest-row-${ids['Transport']}')),
        findsOneWidget,
      );
      expect(find.text('Add 1 budget'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('says so when there is no history yet', (tester) async {
      // Only this month's spending: no complete month to average.
      await spend('Food & Dining', 500, DateTime(2026, 11, 3));
      await pumpBudgets(tester);
      await tester.tap(suggestTile);
      await settle(tester);

      expect(find.text('Not enough history yet'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);

      await tester.tap(find.text('Got it'));
      await settle(tester);
      expect(find.text('Not enough history yet'), findsNothing);

      await drain(tester);
    });

    testWidgets('one complete month is averaged as one, and the sheet says so', (
      tester,
    ) async {
      await spend('Food & Dining', 4300, DateTime(2026, 10, 9));
      await pumpBudgets(tester);
      await tester.tap(suggestTile);
      await settle(tester);

      expect(
        find.text(
          'Average monthly spend over your last full month, rounded up to ₹500.',
        ),
        findsOneWidget,
      );
      expect(find.text('₹4,500'), findsOneWidget);

      await drain(tester);
    });

    testWidgets('each row is a labelled checkbox, 48dp or taller', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await seedHistory();
      await pumpBudgets(tester);
      await tester.tap(suggestTile);
      await settle(tester);

      final row = find.byKey(ValueKey('suggest-row-${ids['Food & Dining']}'));
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      final node = tester.getSemantics(row);
      expect(
        node.label,
        'Food & Dining, suggested budget 14,000 rupees a month, averaging 14,000 rupees',
      );
      expect(node.flagsCollection.isChecked, CheckedState.isTrue);

      await tester.tap(row);
      await settle(tester);
      expect(
        tester.getSemantics(row).flagsCollection.isChecked,
        CheckedState.isFalse,
      );

      handle.dispose();
      await drain(tester);
    });
  });
}
