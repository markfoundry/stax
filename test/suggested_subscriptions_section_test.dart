import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/subscription_providers.dart';
import 'package:stax/ui/screens/settings/recurring_entries_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = openTestDatabase();
    categoryId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Entertainment',
        color: '#FF7043',
        icon: 'movie',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() => db.close());

  /// Four monthly charges ending last month, on a day every month has.
  Future<void> addMonthlyHistory({
    String payee = 'Netflix',
    int amount = 64900,
  }) async {
    final now = DateTime.now();
    for (var back = 4; back >= 1; back--) {
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: amount,
          type: TransactionType.expense,
          categoryId: categoryId,
          payee: Value(payee),
          occurredAt: DateTime(now.year, now.month - back, 20, 9),
        ),
      );
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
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
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  final addBtn = find.byKey(
    const ValueKey('subscription-suggest-add-payee:netflix'),
  );
  final dismissBtn = find.byKey(
    const ValueKey('subscription-suggest-dismiss-payee:netflix'),
  );

  testWidgets('shows nothing without a repeating charge', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Suggested from your history'), findsNothing);
    expect(find.text('No recurring entries yet'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('lists a detected subscription with both actions', (
    tester,
  ) async {
    await addMonthlyHistory();
    await pumpScreen(tester);

    expect(find.text('Suggested from your history'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.textContaining('Every month'), findsOneWidget);
    expect(find.textContaining('seen 4 times'), findsOneWidget);
    expect(find.text('Add as recurring'), findsOneWidget);
    expect(find.text('Not a subscription'), findsOneWidget);
    expect(tester.getSize(addBtn).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(dismissBtn).height, greaterThanOrEqualTo(48));

    await drainPendingTimers(tester);
  });

  testWidgets('Add as recurring creates the rule once and the card goes', (
    tester,
  ) async {
    await addMonthlyHistory();
    await pumpScreen(tester);

    await tester.tap(addBtn);
    await tester.tap(addBtn, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final rules = await db.recurringRuleRepository.getAll();
    expect(rules, hasLength(1));
    final rule = rules.single;
    final today = DateTime.now();
    expect(rule.payee, 'Netflix');
    expect(rule.amountPaise, 64900);
    expect(rule.categoryId, categoryId);
    expect(rule.frequency, RecurringFrequency.monthly);
    expect(rule.anchorDay, 20);
    expect(rule.nextRunAt.day, 20);
    expect(
      rule.nextRunAt.isAfter(DateTime(today.year, today.month, today.day)),
      isTrue,
    );

    expect(find.text('Suggested from your history'), findsNothing);
    expect(find.textContaining('Netflix added'), findsOneWidget);
    // The new rule now shows in the list proper.
    expect(find.textContaining('Every month · next'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('a freshly added rule does not post a past charge', (
    tester,
  ) async {
    await addMonthlyHistory();
    await pumpScreen(tester);
    await tester.tap(addBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final before = (await db.transactionRepository.getAll()).length;

    final created = await db.recurringRuleRepository.generateDueTransactions();

    expect(created, isEmpty);
    expect((await db.transactionRepository.getAll()).length, before);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Not a subscription hides it, persists, and Undo brings it back',
    (tester) async {
      await addMonthlyHistory();
      await pumpScreen(tester);

      await tester.tap(dismissBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Suggested from your history'), findsNothing);
      expect(await db.recurringRuleRepository.getAll(), isEmpty);
      final stored = await SharedPreferences.getInstance();
      expect(stored.getStringList(SubscriptionPrefsNotifier.dismissedKey), [
        'payee:netflix',
      ]);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Suggested from your history'), findsOneWidget);
      expect(
        stored.getStringList(SubscriptionPrefsNotifier.dismissedKey),
        isEmpty,
      );

      await drainPendingTimers(tester);
    },
  );

  testWidgets('a rule that already covers the payee hides the suggestion', (
    tester,
  ) async {
    await addMonthlyHistory();
    await db.recurringRuleRepository.create(
      RecurringRulesCompanion.insert(
        amountPaise: 64900,
        type: TransactionType.expense,
        categoryId: categoryId,
        payee: const Value('NETFLIX'),
        frequency: RecurringFrequency.monthly,
        nextRunAt: DateTime.now().add(const Duration(days: 10)),
      ),
    );
    await pumpScreen(tester);

    expect(find.text('Suggested from your history'), findsNothing);

    await drainPendingTimers(tester);
  });
}
