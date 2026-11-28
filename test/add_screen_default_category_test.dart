// Which category a new entry starts on: the one the newest entry of the same
// kind used, never silently the first in the list unless there is no history.

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/receipt_scan/parsed_receipt.dart';
import 'package:stax/state/add_suggestion_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/add/category_chip_row.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late Map<String, int> ids;

  setUp(() async {
    db = openTestDatabase(seed: true);
    ids = {for (final c in await db.categoryRepository.getAll()) c.name: c.id};
  });

  tearDown(() => db.close());

  final firstExpense = 'Food & Dining';

  Future<void> log(
    String category, {
    required int daysAgo,
    TransactionType type = TransactionType.expense,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 10000,
      type: type,
      categoryId: ids[category]!,
      occurredAt: DateTime.now().subtract(Duration(days: daysAgo)),
    ),
  );

  Future<void> pumpAdd(
    WidgetTester tester, {
    Widget screen = const AddScreen(),
    List<Override> overrides = const [],
    Duration pumpEach = const Duration(milliseconds: 300),
    int settlePumps = 3,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), ...overrides],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => screen)),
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
    for (var i = 0; i < settlePumps; i++) {
      await tester.pump(pumpEach);
    }
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  /// The category whose chip carries the check mark.
  String? chosen(WidgetTester tester) {
    final checks = find.descendant(
      of: find.byType(CategoryChipRow),
      matching: find.byIcon(Icons.check),
    );
    if (checks.evaluate().isEmpty) return null;
    expect(checks, findsOneWidget);
    final chip = find.ancestor(
      of: checks,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.contains('-chip-'),
      ),
    );
    final id = int.parse(
      (chip.evaluate().first.widget.key! as ValueKey<String>).value
          .split('-')
          .last,
    );
    return ids.entries.firstWhere((e) => e.value == id).key;
  }

  Future<void> save(WidgetTester tester, String amount) async {
    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      amount,
    );
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('with no history it starts on the first category', (
    tester,
  ) async {
    await pumpAdd(tester);
    expect(chosen(tester), firstExpense);

    await save(tester, '50');
    expect(
      (await db.transactionRepository.getAll()).single.categoryId,
      ids[firstExpense],
    );
    await drainPendingTimers(tester);
  });

  testWidgets('it starts on the newest entry\'s category and saves it', (
    tester,
  ) async {
    await log('Food & Dining', daysAgo: 5);
    await log('Transport', daysAgo: 1);
    await log('Bills', daysAgo: 3);
    await pumpAdd(tester);
    expect(chosen(tester), 'Transport');

    await save(tester, '50');
    final saved = (await db.transactionRepository.getAll()).first;
    expect(saved.amountPaise, 5000);
    expect(saved.categoryId, ids['Transport']);
    await drainPendingTimers(tester);
  });

  testWidgets('a save before the default has loaded waits for it', (
    tester,
  ) async {
    final gate = Completer<void>();
    await pumpAdd(
      tester,
      overrides: [
        lastUsedCategoryIdsProvider.overrideWith((ref) async {
          await gate.future;
          return {TransactionType.expense: ids['Transport']!};
        }),
      ],
    );
    // No guess at a category while the default is still being worked out.
    expect(find.byType(CategoryChipRow), findsNothing);

    await save(tester, '50');
    expect(await db.transactionRepository.getAll(), isEmpty); // held back

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final saved = (await db.transactionRepository.getAll()).single;
    expect(saved.amountPaise, 5000);
    expect(saved.categoryId, ids['Transport']);
    await drainPendingTimers(tester);
  });

  testWidgets('Income has its own default, and Spend comes back', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await log('Other', daysAgo: 2, type: TransactionType.income);
    await pumpAdd(tester);
    expect(chosen(tester), 'Transport');

    await tester.tap(find.text('Income'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(chosen(tester), 'Other');

    await tester.tap(find.text('Spend'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(chosen(tester), 'Transport');
    await drainPendingTimers(tester);
  });

  testWidgets('Income with no income history starts on an income category', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await pumpAdd(tester);

    await tester.tap(find.text('Income'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final categories = await db.categoryRepository.getAll();
    final firstIncome = categories.firstWhere(
      (c) => c.kind != CategoryKind.expense,
    );
    expect(chosen(tester), firstIncome.name);
    await drainPendingTimers(tester);
  });

  testWidgets('an archived category is never the default', (tester) async {
    await log('Food & Dining', daysAgo: 4);
    await log('Transport', daysAgo: 1);
    await db.categoryRepository.updateCategory(
      ids['Transport']!,
      const CategoriesCompanion(archived: Value(true)),
    );
    await pumpAdd(tester);
    expect(chosen(tester), 'Food & Dining');
    await drainPendingTimers(tester);
  });

  testWidgets('a category from the widget chip beats the history', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await pumpAdd(
      tester,
      screen: AddScreen(
        initialType: TransactionType.expense,
        prefillCategoryId: ids['Bills'],
      ),
    );
    expect(chosen(tester), 'Bills');
    await drainPendingTimers(tester);
  });

  testWidgets('a widget button with no category uses the history', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await log('Other', daysAgo: 2, type: TransactionType.income);
    await pumpAdd(
      tester,
      screen: const AddScreen(initialType: TransactionType.income),
    );
    expect(chosen(tester), 'Other');
    await drainPendingTimers(tester);
  });

  testWidgets('a receipt\'s guessed category beats the history', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await pumpAdd(
      tester,
      screen: const AddScreen(
        prefill: ParsedReceipt(
          amountPaise: 48000,
          payee: 'Swiggy',
          categoryGuess: 'food',
          source: TransactionSource.scan,
        ),
      ),
    );
    expect(chosen(tester), 'Food & Dining');
    await drainPendingTimers(tester);
  });

  testWidgets('a receipt with no guess falls back to the history', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await pumpAdd(
      tester,
      screen: const AddScreen(
        prefill: ParsedReceipt(
          amountPaise: 10000,
          payee: 'Some Random Shop',
          source: TransactionSource.share,
        ),
      ),
    );
    expect(chosen(tester), 'Transport');
    await drainPendingTimers(tester);
  });

  testWidgets('editing keeps the entry\'s own category', (tester) async {
    await log('Transport', daysAgo: 1);
    await log('Bills', daysAgo: 9);
    final bills = (await db.transactionRepository.getAll()).last;
    await pumpAdd(tester, screen: AddScreen(editing: bills));
    expect(chosen(tester), 'Bills');
    await drainPendingTimers(tester);
  });

  testWidgets('Save and add another stays on a guessed category', (
    tester,
  ) async {
    await log('Transport', daysAgo: 1);
    await pumpAdd(
      tester,
      screen: const AddScreen(
        prefill: ParsedReceipt(
          amountPaise: 48000,
          payee: 'Swiggy',
          categoryGuess: 'food',
          source: TransactionSource.scan,
        ),
      ),
    );
    expect(chosen(tester), 'Food & Dining');

    await tester.tap(
      find.byKey(const ValueKey('add-save-and-add-another-btn')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // The guess is spent, and the history says Transport, but the next
    // entry stays where the last one was filed.
    expect(chosen(tester), 'Food & Dining');
    await drainPendingTimers(tester);
  });
}
