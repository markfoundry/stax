import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/services/budget_suggestions.dart';

import 'database_providers.dart';
import 'transaction_providers.dart';

/// What the Suggest budgets sheet shows for one viewed month.
class BudgetSuggestions {
  final List<BudgetSuggestion> suggestions;

  /// How many complete months the averages cover (0 with no history yet).
  final int monthsUsed;

  const BudgetSuggestions({
    required this.suggestions,
    required this.monthsUsed,
  });
}

/// Per-category budget suggestions for the viewed [MonthKey]: the average
/// monthly spend over the complete months before it (see [suggestionWindow]),
/// leaving out categories that already have a budget that month, archived
/// ones and income-only ones.
final budgetSuggestionsProvider = FutureProvider.autoDispose
    .family<BudgetSuggestions, MonthKey>((ref, viewed) async {
      final transactions = ref.watch(transactionRepositoryProvider);
      final categories = await ref.watch(categoriesProvider.future);
      final budgets = await ref.watch(
        budgetVsSpentForMonthProvider(viewed).future,
      );
      final current = ref.watch(currentMonthProvider);

      // Only the month of the first transaction matters to the window, and
      // that is one aggregate read, not every row.
      final earliest = await ref.watch(earliestMonthProvider.future);
      final first = earliest == null
          ? null
          : DateTime(earliest.year, earliest.month);
      final window = suggestionWindow(
        viewed: viewed,
        current: current,
        firstTransactionAt: first,
      );

      final monthlySpend = <List<CategorySpend>>[
        for (final m in window)
          await transactions.spendByCategoryForMonth(m.year, m.month),
      ];

      final excluded = <int>{
        for (final b in budgets)
          if (b.categoryId != null) b.categoryId!,
        for (final c in categories)
          if (c.archived || c.kind == CategoryKind.income) c.id,
      };
      return BudgetSuggestions(
        suggestions: suggestBudgets(
          monthlySpend: monthlySpend,
          excludeCategoryIds: excluded,
        ),
        monthsUsed: window.length,
      );
    });
