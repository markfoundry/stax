// Dedicated widget test for RecurringEntriesScreen's add -> edit -> delete
// loop, plus the generate-due-on-open wiring (see widget_test.dart's header
// comment on why this can't be exercised through the full app shell).

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/settings/recurring_entries_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
  });

  tearDown(() => db.close());

  /// Tall enough that the whole add/edit sheet (type, amount, category
  /// grid, name, frequency, interval, dates, active toggle, save + delete)
  /// renders without needing to scroll to reach an off-screen control mid
  /// test - same fix as categories_screen_test.dart's identical sheet.
  Future<void> pumpRecurringScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const RecurringEntriesScreen(),
        ),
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

  Future<int> createRentRule({DateTime? nextRunAt}) {
    return db.recurringRuleRepository.create(
      RecurringRulesCompanion.insert(
        amountPaise: 150000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Rent'),
        frequency: RecurringFrequency.monthly,
        nextRunAt: nextRunAt ?? DateTime(2026, 7, 1),
      ),
    );
  }

  testWidgets('shows the empty state with no recurring entries', (
    tester,
  ) async {
    await pumpRecurringScreen(tester);

    expect(find.text('No recurring entries yet'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Add recurring entry creates it via the form sheet', (
    tester,
  ) async {
    await pumpRecurringScreen(tester);

    await tester.tap(find.text('+ Add recurring'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Title and (not-yet-editing) save button both read "Add recurring
    // entry" - two matches, not one, confirms the sheet is open.
    expect(find.text('Add recurring entry'), findsNWidgets(2));

    await tester.enterText(
      find.byKey(const ValueKey('recurring-amount-field')),
      '199',
    );
    await tester.enterText(
      find.byKey(const ValueKey('recurring-payee-field')),
      'Netflix',
    );
    await tester.tap(find.text('Weekly'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add)); // interval stepper: 1 -> 2
    await tester.pump();

    expect(find.textContaining('Every 2 weeks'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('recurring-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Netflix'), findsOneWidget);
    final created = (await db.recurringRuleRepository.getAll()).firstWhere(
      (r) => r.payee == 'Netflix',
    );
    expect(created.amountPaise, 19900);
    expect(created.frequency, RecurringFrequency.weekly);
    expect(created.interval, 2);
    expect(created.active, isTrue);
    expect(
      created.categoryId,
      foodId,
    ); // first expense-eligible category, left at its default pick

    await drainPendingTimers(tester);
  });

  testWidgets('Switching type to Income filters the category grid', (
    tester,
  ) async {
    await pumpRecurringScreen(tester);

    await tester.tap(find.text('+ Add recurring'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text('Food & Dining'),
      findsOneWidget,
    ); // expense-kind category, visible by default

    await tester.tap(find.text('Income'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text('Food & Dining'),
      findsNothing,
    ); // expense-only category dropped from the grid

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Tapping a recurring entry opens edit mode and saving updates it',
    (tester) async {
      await createRentRule();
      await pumpRecurringScreen(tester);

      expect(find.text('Rent'), findsOneWidget);
      await tester.tap(find.text('Rent'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Edit recurring entry'), findsOneWidget);
      expect(find.text('1500'), findsOneWidget); // 150000 paise -> "1500"

      await tester.enterText(
        find.byKey(const ValueKey('recurring-amount-field')),
        '2000',
      );
      await tester.tap(find.byKey(const ValueKey('recurring-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final updated = (await db.recurringRuleRepository.getAll()).firstWhere(
        (r) => r.payee == 'Rent',
      );
      expect(updated.amountPaise, 200000);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('swipe-to-delete asks for confirmation, then removes the entry', (
    tester,
  ) async {
    final ruleId = await createRentRule();
    await pumpRecurringScreen(tester);

    await tester.drag(find.text('Rent'), const Offset(-500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Delete this recurring entry?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await db.recurringRuleRepository.getById(ruleId), isNull);

    await drainPendingTimers(tester);
  });

  testWidgets('Delete link in the edit sheet removes the entry', (
    tester,
  ) async {
    final ruleId = await createRentRule();
    await pumpRecurringScreen(tester);

    await tester.tap(find.text('Rent'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('recurring-delete-link')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Delete this recurring entry?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await db.recurringRuleRepository.getById(ruleId), isNull);

    await drainPendingTimers(tester);
  });

  testWidgets('Opening the screen materializes an already-due recurring rule', (
    tester,
  ) async {
    // Due yesterday, so exactly one occurrence is owed regardless of what
    // today's date happens to be. The exact multi-period arithmetic is
    // covered in recurring_rule_repository_test.dart, where `asOf` can be
    // pinned; this test only proves the screen triggers the catch-up.
    final now = DateTime.now();
    final dueYesterday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 1));
    final ruleId = await createRentRule(nextRunAt: dueYesterday);

    await pumpRecurringScreen(tester);
    await tester.pump(const Duration(milliseconds: 500));

    final transactions = await db.transactionRepository.getAll();
    expect(transactions, hasLength(1));
    expect(transactions.single.recurringRuleId, ruleId);
    expect(transactions.single.occurredAt, dueYesterday);

    // The contract is "advances nextRunAt PAST asOf", not "advances it by
    // one period" - a rule left behind the clock would never catch up.
    final rule = await db.recurringRuleRepository.getById(ruleId);
    expect(rule!.nextRunAt.isAfter(now), isTrue);

    await drainPendingTimers(tester);
  });

  testWidgets('a rule row follows the currency setting', (tester) async {
    await createRentRule();
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(currencyCode: Value('USD')),
    );
    await pumpRecurringScreen(tester);

    expect(find.text('\$1,500'), findsOneWidget);
    expect(find.text('₹1,500'), findsNothing);

    await drainPendingTimers(tester);
  });
}
