import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late int transportId;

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
    transportId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Transport',
        color: '#42A5F5',
        icon: 'directions_car',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() => db.close());

  // Regression: matching used to be `periodStart == the 1st of this month`,
  // so every monthly budget silently disappeared from the Budgets screen on
  // the 1st and had to be re-created by hand, every month.
  group('monthly budgets carry forward', () {
    test('a July budget is still in effect in September', () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 500000,
          periodStart: DateTime(2026, 7),
        ),
      );

      final september = await db.budgetRepository.budgetVsSpentForMonth(
        2026,
        9,
      );

      expect(september, hasLength(1));
      expect(september.single.budgetedPaise, 500000);
    });

    test('a newer budget supersedes the carried-forward one', () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 500000,
          periodStart: DateTime(2026, 7),
        ),
      );
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 800000,
          periodStart: DateTime(2026, 9),
        ),
      );

      final august = await db.budgetRepository.budgetVsSpentForMonth(2026, 8);
      final september = await db.budgetRepository.budgetVsSpentForMonth(
        2026,
        9,
      );

      expect(august.single.budgetedPaise, 500000, reason: 'still the old cap');
      expect(september.single.budgetedPaise, 800000);
    });

    test('a future budget does not apply yet', () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 500000,
          periodStart: DateTime(2026, 12),
        ),
      );

      expect(await db.budgetRepository.budgetVsSpentForMonth(2026, 9), isEmpty);
    });

    test('spend is still scoped to the month being asked about', () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 500000,
          periodStart: DateTime(2026, 7),
        ),
      );
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 120000,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 5),
        ),
      );
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 30000,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(2026, 9, 5),
        ),
      );

      expect(
        (await db.budgetRepository.budgetVsSpentForMonth(
          2026,
          9,
        )).single.spentPaise,
        30000,
        reason: 'the budget carries forward; the spend against it does not',
      );
    });

    test('budgetForMonth finds only an exact-month row', () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 500000,
          periodStart: DateTime(2026, 7),
        ),
      );

      expect(
        await db.budgetRepository.budgetForMonth(
          categoryId: foodId,
          year: 2026,
          month: 7,
        ),
        isNotNull,
      );
      expect(
        await db.budgetRepository.budgetForMonth(
          categoryId: foodId,
          year: 2026,
          month: 9,
        ),
        isNull,
        reason: 'carried forward, but not stamped for September',
      );
    });
  });

  test('create + getById round-trips a budget', () async {
    final id = await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: Value(foodId),
        amountPaise: 500000,
        periodStart: DateTime(2026, 7),
      ),
    );

    final budget = await db.budgetRepository.getById(id);

    expect(budget, isNotNull);
    expect(budget!.amountPaise, 500000);
    expect(budget.periodType, BudgetPeriodType.monthly); // default
    expect(budget.categoryId, foodId);
  });

  test('categoryId null means an overall budget', () async {
    final id = await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 2000000,
        periodStart: DateTime(2026, 7),
      ),
    );

    final budget = await db.budgetRepository.getById(id);

    expect(budget!.categoryId, isNull);
  });

  test('updateBudget and deleteBudget work', () async {
    final id = await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: Value(foodId),
        amountPaise: 500000,
        periodStart: DateTime(2026, 7),
      ),
    );

    await db.budgetRepository.updateBudget(
      id,
      const BudgetsCompanion(amountPaise: Value(600000)),
    );
    expect((await db.budgetRepository.getById(id))!.amountPaise, 600000);

    await db.budgetRepository.deleteBudget(id);
    expect(await db.budgetRepository.getById(id), isNull);
  });

  test(
    'unique index on (categoryId, periodStart) rejects a duplicate budget',
    () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 500000,
          periodStart: DateTime(2026, 7),
        ),
      );

      expect(
        () => db.budgetRepository.create(
          BudgetsCompanion.insert(
            categoryId: Value(foodId),
            amountPaise: 700000,
            periodStart: DateTime(2026, 7),
          ),
        ),
        throwsA(anything),
      );
    },
  );

  test(
    'budgetVsSpentForMonth sums only the matching category, overall sums everything',
    () async {
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: Value(foodId),
          amountPaise: 20000,
          periodStart: DateTime(2026, 7),
        ),
      );
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          amountPaise: 100000,
          periodStart: DateTime(2026, 7),
        ),
      );

      Future<void> spend(int categoryId, int amountPaise, int day) => db
          .transactionRepository
          .create(
            TransactionsCompanion.insert(
              amountPaise: amountPaise,
              type: TransactionType.expense,
              categoryId: categoryId,
              occurredAt: DateTime(2026, 7, day),
            ),
          )
          .then((_) {});

      await spend(foodId, 15000, 5);
      await spend(transportId, 3000, 6);

      final results = await db.budgetRepository.budgetVsSpentForMonth(2026, 7);
      final foodBudget = results.firstWhere((r) => r.categoryId == foodId);
      final overallBudget = results.firstWhere((r) => r.categoryId == null);

      expect(foodBudget.spentPaise, 15000);
      expect(foodBudget.isOverBudget, isFalse);
      expect(overallBudget.spentPaise, 18000); // 15000 + 3000, every category
      expect(overallBudget.remainingPaise, 82000);
    },
  );
}
