import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import 'database_providers.dart';

/// A specific (year, month). Dart records get structural `==`/`hashCode`
/// for free, which is exactly what Riverpod's `.family` needs to cache and
/// dedupe provider instances by value.
typedef MonthKey = ({int year, int month});

MonthKey currentMonthKey() {
  final now = DateTime.now();
  return (year: now.year, month: now.month);
}

/// The month Home/Analytics/Budgets are currently looking at. Defaults to
/// the current month; phase 1 doesn't add month-navigation UI yet (the
/// wireframe's Home breadcrumb is a static label), but screens already
/// watch this instead of computing "now" themselves so that's a pure UI
/// addition later, not a re-plumbing.
class SelectedMonth extends Notifier<MonthKey> {
  @override
  MonthKey build() => currentMonthKey();

  // ignore: unused_element
  void set(MonthKey month) => state = month;
}

final selectedMonthProvider = NotifierProvider<SelectedMonth, MonthKey>(
  SelectedMonth.new,
);

final categoriesProvider = StreamProvider<List<Category>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchAll(),
);

final accountsProvider = StreamProvider<List<Account>>(
  (ref) => ref.watch(accountRepositoryProvider).watchAll(),
);

final budgetsProvider = StreamProvider<List<Budget>>(
  (ref) => ref.watch(budgetRepositoryProvider).watchAll(),
);

/// All recurring rules. Backs Settings' "Recurring entries" row (active
/// count) and its list screen.
final recurringRulesProvider = StreamProvider<List<RecurringRule>>(
  (ref) => ref.watch(recurringRuleRepositoryProvider).watchAll(),
);

/// All savings goals. Backs the (future) Savings Goals screen.
final savingsGoalsProvider = StreamProvider<List<SavingsGoal>>(
  (ref) => ref.watch(savingsGoalRepositoryProvider).watchAll(),
);

/// All transactions, newest first. Backs the Transactions screen, which
/// shows every transaction (not just the current month) with search/filter
/// applied client-side on top of this reactive stream.
final allTransactionsProvider = StreamProvider<List<Transaction>>(
  (ref) => ref.watch(transactionRepositoryProvider).watchAll(),
);

/// Most recent transactions across all time, for Home's activity row.
final recentTransactionsProvider =
    StreamProvider.family<List<Transaction>, int>(
      (ref, limit) =>
          ref.watch(transactionRepositoryProvider).recentTransactions(limit),
    );

final transactionsForMonthProvider =
    StreamProvider.family<List<Transaction>, MonthKey>(
      (ref, month) => ref
          .watch(transactionRepositoryProvider)
          .transactionsForMonth(month.year, month.month),
    );

// The aggregate queries below (totals / category split / budget-vs-spent)
// return Futures, not Streams - TransactionRepository/BudgetRepository have
// no watching variant of them. Each one also `ref.watch`es the plain
// transactionsForMonthProvider stream purely so it re-fetches whenever the
// transactions table changes (drift's own dependency tracking is what
// makes that stream reactive in the first place), which keeps these live
// without duplicating any aggregation logic client-side.

final totalSpentForMonthProvider = FutureProvider.family<int, MonthKey>((
  ref,
  month,
) async {
  ref.watch(transactionsForMonthProvider(month));
  return ref
      .watch(transactionRepositoryProvider)
      .totalSpentForMonth(month.year, month.month);
});

final totalIncomeForMonthProvider = FutureProvider.family<int, MonthKey>((
  ref,
  month,
) async {
  ref.watch(transactionsForMonthProvider(month));
  return ref
      .watch(transactionRepositoryProvider)
      .totalIncomeForMonth(month.year, month.month);
});

/// Per-day expense totals for [month] (index 0 = the 1st), oldest first -
/// backs the Analytics calendar heatmap.
final dailySpendForMonthProvider = FutureProvider.family<List<int>, MonthKey>((
  ref,
  month,
) async {
  ref.watch(transactionsForMonthProvider(month));
  return ref
      .watch(transactionRepositoryProvider)
      .dailySpendForMonth(month.year, month.month);
});

final spendByCategoryForMonthProvider =
    FutureProvider.family<List<CategorySpend>, MonthKey>((ref, month) async {
      ref.watch(transactionsForMonthProvider(month));
      return ref
          .watch(transactionRepositoryProvider)
          .spendByCategoryForMonth(month.year, month.month);
    });

final budgetVsSpentForMonthProvider =
    FutureProvider.family<List<BudgetVsSpent>, MonthKey>((ref, month) async {
      ref.watch(transactionsForMonthProvider(month));
      ref.watch(budgetsProvider);
      return ref
          .watch(budgetRepositoryProvider)
          .budgetVsSpentForMonth(month.year, month.month);
    });

/// A trailing window of per-month totals ending at [endMonth] (inclusive),
/// for one [TransactionType]. Backs the Analytics trend chart; `months`
/// defaults to 6 to match the wireframe.
typedef TrendKey = ({MonthKey endMonth, TransactionType type, int months});

final monthlyTotalsProvider = FutureProvider.family<List<MonthSpend>, TrendKey>(
  (ref, key) async {
    // allTransactionsProvider (not the month-scoped stream) is the signal
    // here since the trend spans several months, not just endMonth - any of
    // drift's watch() streams over the transactions table re-fires on every
    // write to it regardless of the stream's own WHERE clause, so this is
    // just the least misleading one to reference for a multi-month window.
    ref.watch(allTransactionsProvider);
    return ref
        .watch(transactionRepositoryProvider)
        .monthlyTotals(
          key.endMonth.year,
          key.endMonth.month,
          key.type,
          months: key.months,
        );
  },
);
