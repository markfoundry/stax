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

/// How often one category was used for an expense in a window. Backs the
/// Quick add widget's category chips.
class CategoryUse {
  final int categoryId;
  final String categoryName;
  final String categoryColor;

  /// Number of expense transactions in that category within the window.
  final int uses;

  const CategoryUse({
    required this.categoryId,
    required this.categoryName,
    required this.categoryColor,
    required this.uses,
  });

  @override
  String toString() =>
      'CategoryUse(categoryId: $categoryId, categoryName: $categoryName, '
      'uses: $uses)';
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

/// How many rows currently reference a category - backs the delete
/// confirmation copy in Settings > Categories (see
/// CategoryRepository.usageOf / deleteCategoryReassigningTo). All zero means
/// a plain delete; anything nonzero means those rows move to "Other" first.
class CategoryUsage {
  final int transactionCount;
  final int budgetCount;
  final int recurringRuleCount;

  const CategoryUsage({
    required this.transactionCount,
    required this.budgetCount,
    required this.recurringRuleCount,
  });

  bool get isEmpty =>
      transactionCount == 0 && budgetCount == 0 && recurringRuleCount == 0;

  int get totalCount => transactionCount + budgetCount + recurringRuleCount;

  @override
  String toString() =>
      'CategoryUsage(transactionCount: $transactionCount, '
      'budgetCount: $budgetCount, recurringRuleCount: $recurringRuleCount)';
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

/// One distinct payee from the transaction history, with what its newest
/// transaction used. Backs the Add screen's payee suggestions.
class PayeeUse {
  /// The payee as last written, trimmed.
  final String payee;

  /// How many scanned transactions carry this payee (ignoring case).
  final int uses;

  /// When its newest transaction happened.
  final DateTime lastUsedAt;

  /// Category and account of that newest transaction.
  final int categoryId;
  final int? accountId;

  const PayeeUse({
    required this.payee,
    required this.uses,
    required this.lastUsedAt,
    required this.categoryId,
    required this.accountId,
  });

  @override
  String toString() =>
      'PayeeUse(payee: $payee, uses: $uses, categoryId: $categoryId, '
      'accountId: $accountId)';
}
