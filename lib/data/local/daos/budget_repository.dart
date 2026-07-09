import 'package:drift/drift.dart';

import '../app_database.dart';
import '../enums.dart';
import '../models/query_results.dart';
import '../tables.dart';
import '../utils/month_range.dart';

part 'budget_repository.g.dart';

typedef _MonthRange = ({DateTime start, DateTime endExclusive});

@DriftAccessor(tables: [Budgets, Categories, Transactions])
class BudgetRepository extends DatabaseAccessor<AppDatabase>
    with _$BudgetRepositoryMixin {
  BudgetRepository(super.db);

  Future<int> create(BudgetsCompanion entry) => into(budgets).insert(entry);

  Future<Budget?> getById(int id) =>
      (select(budgets)..where((b) => b.id.equals(id))).getSingleOrNull();

  Future<List<Budget>> getAll() => select(budgets).get();

  Stream<List<Budget>> watchAll() => select(budgets).watch();

  Future<int> updateBudget(int id, BudgetsCompanion entry) =>
      (update(budgets)..where((b) => b.id.equals(id))).write(entry);

  Future<int> deleteBudget(int id) =>
      (delete(budgets)..where((b) => b.id.equals(id))).go();

  /// Every monthly budget for [year]-[month] joined with how much was
  /// actually spent against it (overall budget = every expense that month;
  /// a per-category budget = expenses in that category that month). Backs
  /// the Budgets screen.
  Future<List<BudgetVsSpent>> budgetVsSpentForMonth(int year, int month) async {
    final range = monthRange(year, month);

    final budgetRows =
        await (select(budgets)..where(
          (b) =>
              b.periodStart.equals(range.start) &
              b.periodType.equalsValue(BudgetPeriodType.monthly),
        )).get();

    final results = <BudgetVsSpent>[];
    for (final budget in budgetRows) {
      String? categoryName;
      final categoryId = budget.categoryId;
      if (categoryId != null) {
        final category =
            await (select(
              categories,
            )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
        categoryName = category?.name;
      }

      final totalPaise = transactions.amountPaise.sum();
      final spentQuery =
          selectOnly(transactions)
            ..addColumns([totalPaise])
            ..where(_spendPredicateForBudget(categoryId, range));
      final spentRow = await spentQuery.getSingle();

      results.add(
        BudgetVsSpent(
          budgetId: budget.id,
          categoryId: categoryId,
          categoryName: categoryName,
          budgetedPaise: budget.amountPaise,
          spentPaise: spentRow.read(totalPaise) ?? 0,
        ),
      );
    }
    return results;
  }

  /// Expense transactions in-range; additionally scoped to [categoryId]
  /// unless it's null (the "overall" budget counts every category).
  Expression<bool> _spendPredicateForBudget(
    int? categoryId,
    _MonthRange range,
  ) {
    final inRange =
        transactions.type.equalsValue(TransactionType.expense) &
        transactions.occurredAt.isBiggerOrEqualValue(range.start) &
        transactions.occurredAt.isSmallerThanValue(range.endExclusive);
    if (categoryId == null) {
      return inRange;
    }
    return inRange & transactions.categoryId.equals(categoryId);
  }
}
