/// Total expense for one category within a month. Backs the Home donut and
/// the Analytics breakdown.
class CategorySpend {
  final int categoryId;
  final String categoryName;
  final String categoryColor;

  /// Sum of `amountPaise` for expense transactions in that category+month.
  final int totalPaise;

  const CategorySpend({
    required this.categoryId,
    required this.categoryName,
    required this.categoryColor,
    required this.totalPaise,
  });

  @override
  String toString() =>
      'CategorySpend(categoryId: $categoryId, categoryName: $categoryName, '
      'totalPaise: $totalPaise)';
}

/// Total amount (of one [TransactionType]) for a single calendar month.
/// Backs the Analytics trend chart.
class MonthSpend {
  final int year;
  final int month;
  final int totalPaise;

  const MonthSpend({
    required this.year,
    required this.month,
    required this.totalPaise,
  });

  @override
  String toString() =>
      'MonthSpend(year: $year, month: $month, totalPaise: $totalPaise)';
}

/// One budget line joined with how much was actually spent against it in a
/// given month. Backs the Budgets screen.
class BudgetVsSpent {
  final int budgetId;

  /// Null for the "overall" budget.
  final int? categoryId;
  final String? categoryName;

  final int budgetedPaise;
  final int spentPaise;

  const BudgetVsSpent({
    required this.budgetId,
    required this.categoryId,
    required this.categoryName,
    required this.budgetedPaise,
    required this.spentPaise,
  });

  int get remainingPaise => budgetedPaise - spentPaise;

  bool get isOverBudget => spentPaise > budgetedPaise;

  @override
  String toString() =>
      'BudgetVsSpent(budgetId: $budgetId, categoryId: $categoryId, '
      'budgetedPaise: $budgetedPaise, spentPaise: $spentPaise)';
}
