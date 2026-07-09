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
      BudgetsCompanion.insert(amountPaise: 2000000, periodStart: DateTime(2026, 7)),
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
        BudgetsCompanion.insert(amountPaise: 100000, periodStart: DateTime(2026, 7)),
      );

      Future<void> spend(int categoryId, int amountPaise, int day) =>
          db.transactionRepository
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
