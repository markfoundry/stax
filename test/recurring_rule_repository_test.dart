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

  test('dueRules only returns active rules whose nextRunAt has arrived', () async {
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
  });

  test(
    'generateDueTransactions materializes a transaction and advances nextRunAt',
    () async {
      final ruleId = await db.recurringRuleRepository.create(
        monthlyRule(nextRunAt: DateTime(2026, 7, 1)),
      );

      final createdIds = await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 7, 15),
      );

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
      monthlyRule(nextRunAt: DateTime(2026, 7, 1), endAt: DateTime(2026, 7, 20)),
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
