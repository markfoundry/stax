import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  CategoriesCompanion food({String name = 'Food'}) =>
      CategoriesCompanion.insert(
        name: name,
        color: '#FF7043',
        icon: 'restaurant',
        kind: CategoryKind.expense,
      );

  test('create + getById round-trips a category', () async {
    final id = await db.categoryRepository.create(food());

    final category = await db.categoryRepository.getById(id);

    expect(category, isNotNull);
    expect(category!.name, 'Food');
    expect(category.kind, CategoryKind.expense);
    expect(category.archived, isFalse);
  });

  test('getById returns null for a missing id', () async {
    expect(await db.categoryRepository.getById(999), isNull);
  });

  test('getAll returns every category ordered by sortOrder', () async {
    await db.categoryRepository.create(
      food(name: 'Second').copyWith(sortOrder: const Value(1)),
    );
    await db.categoryRepository.create(
      food(name: 'First').copyWith(sortOrder: const Value(0)),
    );

    final all = await db.categoryRepository.getAll();

    expect(all.map((c) => c.name), ['First', 'Second']);
  });

  test('watchAll emits a new list whenever a category changes', () async {
    final emissions = <int>[];
    final sub = db.categoryRepository.watchAll().listen(
      (rows) => emissions.add(rows.length),
    );
    addTearDown(sub.cancel);

    await pumpEventQueue();
    await db.categoryRepository.create(food());
    await pumpEventQueue();

    expect(emissions, [0, 1]);
  });

  test('updateCategory persists changed fields', () async {
    final id = await db.categoryRepository.create(food());

    final rows = await db.categoryRepository.updateCategory(
      id,
      const CategoriesCompanion(archived: Value(true)),
    );
    final updated = await db.categoryRepository.getById(id);

    expect(rows, 1);
    expect(updated!.archived, isTrue);
    expect(updated.name, 'Food'); // untouched fields survive a partial write
  });

  test('deleteCategory removes the row', () async {
    final id = await db.categoryRepository.create(food());

    final rows = await db.categoryRepository.deleteCategory(id);

    expect(rows, 1);
    expect(await db.categoryRepository.getById(id), isNull);
  });

  group('usageOf', () {
    test('is all zeros for a category nothing references', () async {
      final id = await db.categoryRepository.create(food());

      final usage = await db.categoryRepository.usageOf(id);

      expect(usage.isEmpty, isTrue);
      expect(usage.totalCount, 0);
    });

    test(
      'counts transactions, budgets, and recurring rules referencing a category',
      () async {
        final id = await db.categoryRepository.create(food());
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 1000,
            type: TransactionType.expense,
            categoryId: id,
            occurredAt: DateTime(2026, 7, 1),
          ),
        );
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 2000,
            type: TransactionType.expense,
            categoryId: id,
            occurredAt: DateTime(2026, 7, 2),
          ),
        );
        await db.budgetRepository.create(
          BudgetsCompanion.insert(
            categoryId: Value(id),
            amountPaise: 50000,
            periodStart: DateTime(2026, 7),
          ),
        );
        await db.recurringRuleRepository.create(
          RecurringRulesCompanion.insert(
            amountPaise: 5000,
            type: TransactionType.expense,
            categoryId: id,
            frequency: RecurringFrequency.monthly,
            nextRunAt: DateTime(2026, 8, 1),
          ),
        );

        final usage = await db.categoryRepository.usageOf(id);

        expect(usage.transactionCount, 2);
        expect(usage.budgetCount, 1);
        expect(usage.recurringRuleCount, 1);
        expect(usage.isEmpty, isFalse);
        expect(usage.totalCount, 4);
      },
    );
  });

  group('deleteCategoryReassigningTo', () {
    test('throws when fallbackId equals id', () async {
      final id = await db.categoryRepository.create(food());

      expect(
        () => db.categoryRepository.deleteCategoryReassigningTo(id, id),
        throwsArgumentError,
      );
    });

    test('deletes cleanly when nothing references the category', () async {
      final id = await db.categoryRepository.create(food());
      final otherId = await db.categoryRepository.create(food(name: 'Other'));

      final usage = await db.categoryRepository.deleteCategoryReassigningTo(
        id,
        otherId,
      );

      expect(usage.isEmpty, isTrue);
      expect(await db.categoryRepository.getById(id), isNull);
    });

    test(
      'reassigns transactions and recurring rules to the fallback category',
      () async {
        final id = await db.categoryRepository.create(food());
        final otherId = await db.categoryRepository.create(food(name: 'Other'));
        final txId = await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 1000,
            type: TransactionType.expense,
            categoryId: id,
            occurredAt: DateTime(2026, 7, 1),
          ),
        );
        final ruleId = await db.recurringRuleRepository.create(
          RecurringRulesCompanion.insert(
            amountPaise: 5000,
            type: TransactionType.expense,
            categoryId: id,
            frequency: RecurringFrequency.monthly,
            nextRunAt: DateTime(2026, 8, 1),
          ),
        );

        final usage = await db.categoryRepository.deleteCategoryReassigningTo(
          id,
          otherId,
        );

        expect(usage.transactionCount, 1);
        expect(usage.recurringRuleCount, 1);
        expect(
          (await db.transactionRepository.getById(txId))!.categoryId,
          otherId,
        );
        expect(
          (await db.recurringRuleRepository.getById(ruleId))!.categoryId,
          otherId,
        );
        expect(await db.categoryRepository.getById(id), isNull);
      },
    );

    test(
      'reassigns a budget to the fallback when there is no period conflict',
      () async {
        final id = await db.categoryRepository.create(food());
        final otherId = await db.categoryRepository.create(food(name: 'Other'));
        final budgetId = await db.budgetRepository.create(
          BudgetsCompanion.insert(
            categoryId: Value(id),
            amountPaise: 50000,
            periodStart: DateTime(2026, 7),
          ),
        );

        await db.categoryRepository.deleteCategoryReassigningTo(id, otherId);

        final budget = await db.budgetRepository.getById(budgetId);
        expect(budget, isNotNull);
        expect(budget!.categoryId, otherId);
      },
    );

    test(
      'leaves a conflicting-period budget to cascade-delete instead of erroring',
      () async {
        final id = await db.categoryRepository.create(food());
        final otherId = await db.categoryRepository.create(food(name: 'Other'));
        final staleBudgetId = await db.budgetRepository.create(
          BudgetsCompanion.insert(
            categoryId: Value(id),
            amountPaise: 50000,
            periodStart: DateTime(2026, 7),
          ),
        );
        final otherBudgetId = await db.budgetRepository.create(
          BudgetsCompanion.insert(
            categoryId: Value(otherId),
            amountPaise: 90000,
            periodStart: DateTime(2026, 7),
          ),
        );

        // Would violate the (categoryId, periodStart) unique key if
        // reassigned instead of left to cascade - must not throw.
        await db.categoryRepository.deleteCategoryReassigningTo(id, otherId);

        expect(await db.budgetRepository.getById(staleBudgetId), isNull);
        final survivingBudget = await db.budgetRepository.getById(
          otherBudgetId,
        );
        expect(survivingBudget!.amountPaise, 90000); // untouched
        expect(await db.budgetRepository.getAll(), hasLength(1));
      },
    );
  });
}
