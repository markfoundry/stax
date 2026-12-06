import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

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

  RecurringRulesCompanion monthlyRule({DateTime? nextRunAt, DateTime? endAt}) =>
      RecurringRulesCompanion.insert(
        amountPaise: 150000,
        type: TransactionType.expense,
        categoryId: foodId,
        frequency: RecurringFrequency.monthly,
        nextRunAt: nextRunAt ?? DateTime(2026, 7, 1),
        endAt: Value(endAt),
      );

  // Regression: DateTime(y, m, 31) silently NORMALIZES an overflowing day
  // into the next month rather than clamping. A rule anchored on the 31st
  // advanced from Jan 31 used to land on Mar 3 - February never fired, and
  // because the bad date was written back to the DB the rule relocated
  // itself to the 3rd permanently. Rent/salary/subscriptions all live here.
  group('month-end anchors clamp instead of overflowing', () {
    test('a Jan 31 monthly rule fires in February, not March', () async {
      final id = await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 1, 31)),
      );

      // Catch up through to the end of February.
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 2, 28, 23, 59),
      );

      // getAll() returns newest-first; sort so the assertion reads
      // chronologically.
      final occurred =
          (await db.transactionRepository.getAll())
              .map((t) => t.occurredAt)
              .toList()
            ..sort();
      expect(occurred, [
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 28),
      ], reason: 'February clamps to the 28th rather than spilling into March');

      final rule = await db.recurringRuleRepository.getById(id);
      expect(rule!.nextRunAt.month, 3, reason: 'next occurrence is in March');
    });

    test('a Jan 31 rule does not skip February entirely', () async {
      await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 1, 31)),
      );
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 2, 28, 23, 59),
      );

      final february = (await db.transactionRepository.getAll()).where(
        (t) => t.occurredAt.month == 2,
      );
      expect(february, hasLength(1));
    });

    test('an Aug 31 rule clamps into 30-day September', () async {
      await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 8, 31)),
      );
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 9, 30, 23, 59),
      );

      final occurred =
          (await db.transactionRepository.getAll())
              .map((t) => t.occurredAt)
              .toList()
            ..sort();
      expect(occurred, [DateTime(2026, 8, 31), DateTime(2026, 9, 30)]);
    });

    test('the anchor returns to the 31st after a short month', () async {
      // The clamp alone isn't enough: advancing from the clamped Feb 28
      // would ratchet the rule down to the 28th for good. anchorDay is
      // what lets March go back to the 31st.
      await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 1, 31)),
      );

      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 5, 15),
      );

      final occurred =
          (await db.transactionRepository.getAll())
              .map((t) => t.occurredAt)
              .toList()
            ..sort();
      expect(occurred, [
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 28), // clamped
        DateTime(2026, 3, 31), // back to the anchor
        DateTime(2026, 4, 30), // clamped again (April has 30)
      ]);
    });

    test('create derives the anchor from the date the user picked', () async {
      final id = await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 1, 31)),
      );
      expect((await db.recurringRuleRepository.getById(id))!.anchorDay, 31);
    });

    test('a Feb 29 yearly rule clamps to Feb 28 in a non-leap year', () async {
      await db.recurringRuleRepository.create(
        RecurringRulesCompanion.insert(
          amountPaise: 150000,
          type: TransactionType.expense,
          categoryId: foodId,
          frequency: RecurringFrequency.yearly,
          nextRunAt: DateTime(2028, 2, 29),
        ),
      );
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2029, 3, 1),
      );

      final occurred =
          (await db.transactionRepository.getAll())
              .map((t) => t.occurredAt)
              .toList()
            ..sort();
      expect(occurred, [
        DateTime(2028, 2, 29),
        DateTime(2029, 2, 28),
      ], reason: 'not Mar 1 2029, which is where normalization used to land');
    });
  });

  test('catch-up posts every missed period, not just the latest', () async {
    // Three months behind. The single-step version posted one transaction
    // and left nextRunAt still in the past, so the rule never caught up and
    // the other two occurrences were silently lost.
    final ruleId = await db.recurringRuleRepository.create(
      monthlyRule(nextRunAt: DateTime(2026, 4, 10)),
    );

    final createdIds = await db.recurringRuleRepository.generateDueTransactions(
      asOf: DateTime(2026, 7, 5),
    );

    expect(createdIds, hasLength(3));
    final occurred =
        (await db.transactionRepository.getAll())
            .map((t) => t.occurredAt)
            .toList()
          ..sort();
    expect(occurred, [
      DateTime(2026, 4, 10),
      DateTime(2026, 5, 10),
      DateTime(2026, 6, 10),
    ]);

    final rule = await db.recurringRuleRepository.getById(ruleId);
    expect(
      rule!.nextRunAt,
      DateTime(2026, 7, 10),
      reason: 'nextRunAt ends up past asOf, so the rule is caught up',
    );
  });

  test('catch-up stops at endAt instead of posting past it', () async {
    final ruleId = await db.recurringRuleRepository.create(
      monthlyRule(
        nextRunAt: DateTime(2026, 4, 10),
        endAt: DateTime(2026, 5, 20),
      ),
    );

    final createdIds = await db.recurringRuleRepository.generateDueTransactions(
      asOf: DateTime(2026, 7, 5),
    );

    expect(
      createdIds,
      hasLength(2),
      reason: 'April and May only - June is past endAt',
    );
    expect((await db.recurringRuleRepository.getById(ruleId))!.active, isFalse);
  });

  test('create + getById round-trips a recurring rule', () async {
    final id = await db.recurringRuleRepository.create(monthlyRule());

    final rule = await db.recurringRuleRepository.getById(id);

    expect(rule, isNotNull);
    expect(rule!.amountPaise, 150000);
    expect(rule.frequency, RecurringFrequency.monthly);
    expect(rule.interval, 1); // default
    expect(rule.active, isTrue); // default
  });

  test('updateRecurringRule and deleteRecurringRule work', () async {
    final id = await db.recurringRuleRepository.create(monthlyRule());

    await db.recurringRuleRepository.updateRecurringRule(
      id,
      const RecurringRulesCompanion(active: Value(false)),
    );
    expect((await db.recurringRuleRepository.getById(id))!.active, isFalse);

    await db.recurringRuleRepository.deleteRecurringRule(id);
    expect(await db.recurringRuleRepository.getById(id), isNull);
  });

  test(
    'dueRules only returns active rules whose nextRunAt has arrived',
    () async {
      final due = await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 7, 1)),
      );
      await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 8, 1)), // future
      );
      final inactiveId = await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 6, 1)),
      );
      await db.recurringRuleRepository.updateRecurringRule(
        inactiveId,
        const RecurringRulesCompanion(active: Value(false)),
      );

      final result = await db.recurringRuleRepository.dueRules(
        asOf: DateTime(2026, 7, 15),
      );

      expect(result.map((r) => r.id), [due]);
    },
  );

  test(
    'generateDueTransactions materializes a transaction and advances nextRunAt',
    () async {
      final ruleId = await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 7, 1)),
      );

      final createdIds = await db.recurringRuleRepository
          .generateDueTransactions(asOf: DateTime(2026, 7, 15));

      expect(createdIds, hasLength(1));
      final tx = await db.transactionRepository.getById(createdIds.single);
      expect(tx!.recurringRuleId, ruleId);
      expect(tx.amountPaise, 150000);
      expect(tx.occurredAt, DateTime(2026, 7, 1));

      final rule = await db.recurringRuleRepository.getById(ruleId);
      expect(rule!.nextRunAt, DateTime(2026, 8, 1));
      expect(rule.active, isTrue);
    },
  );

  test('generateDueTransactions deactivates a rule once past endAt', () async {
    final ruleId = await db.recurringRuleRepository.create(
      monthlyRule(
        nextRunAt: DateTime(2026, 7, 1),
        endAt: DateTime(2026, 7, 20),
      ),
    );

    await db.recurringRuleRepository.generateDueTransactions(
      asOf: DateTime(2026, 7, 15),
    );

    final rule = await db.recurringRuleRepository.getById(ruleId);
    expect(rule!.active, isFalse); // next run (Aug 1) is past endAt (Jul 20)
  });

  test('generateDueTransactions is idempotent per due date', () async {
    final ruleId = await db.recurringRuleRepository.create(
      monthlyRule(nextRunAt: DateTime(2026, 7, 1)),
    );

    final first = await db.recurringRuleRepository.generateDueTransactions(
      asOf: DateTime(2026, 7, 15),
    );
    final second = await db.recurringRuleRepository.generateDueTransactions(
      asOf: DateTime(2026, 7, 15),
    );

    expect(first, hasLength(1));
    expect(second, isEmpty); // nextRunAt already advanced past Jul 15
    expect(await db.transactionRepository.getAll(), hasLength(1));

    final rule = await db.recurringRuleRepository.getById(ruleId);
    expect(rule!.nextRunAt, DateTime(2026, 8, 1));
  });

  test('generateDueTransactions is a no-op when nothing is due', () async {
    await db.recurringRuleRepository.create(
      monthlyRule(nextRunAt: DateTime(2099, 1, 1)),
    );

    final createdIds = await db.recurringRuleRepository.generateDueTransactions(
      asOf: DateTime(2026, 7, 15),
    );

    expect(createdIds, isEmpty);
    expect(await db.transactionRepository.getAll(), isEmpty);
  });
}
