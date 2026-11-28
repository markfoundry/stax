import 'package:stax/data/local/models/query_results.dart';

/// Budget suggestions: for each expense category, the average monthly spend
/// over the last few COMPLETE months, rounded UP to a tidy amount. Pure and
/// integer-only (paise), so the same history always gives the same numbers.

/// Suggestions are rounded up to a multiple of this (INR 500).
const suggestionStepPaise = 50000;

/// A category averaging less than this a month is not worth a budget (INR 200).
const suggestionFloorPaise = 20000;

/// The most suggestions offered at once, largest first.
const suggestionMaxCount = 8;

/// How many complete months the average looks back over.
const suggestionWindowMonths = 3;

typedef YearMonth = ({int year, int month});

/// One category's suggested monthly cap.
class BudgetSuggestion {
  final int categoryId;
  final String categoryName;
  final String categoryColor;

  /// What it really averaged per month (paise, rounded down).
  final int averagePaise;

  /// [averagePaise] rounded up to the next [suggestionStepPaise].
  final int suggestedPaise;

  const BudgetSuggestion({
    required this.categoryId,
    required this.categoryName,
    required this.categoryColor,
    required this.averagePaise,
    required this.suggestedPaise,
  });

  @override
  String toString() =>
      'BudgetSuggestion($categoryName, avg $averagePaise, '
      'suggested $suggestedPaise)';
}

/// The complete months to average over, oldest first: up to [months] months
/// directly before the earlier of [viewed] and [current] (a budget is never
/// based on the month it is for, or on one that has not finished), and none
/// before the month of [firstTransactionAt]. A month with no activity at all
/// because the user had not started yet must not drag the average down, so
/// that is cut off at the first transaction; empty when there is none.
List<YearMonth> suggestionWindow({
  required YearMonth viewed,
  required YearMonth current,
  required DateTime? firstTransactionAt,
  int months = suggestionWindowMonths,
}) {
  if (firstTransactionAt == null) return const [];
  int index(YearMonth m) => m.year * 12 + (m.month - 1);

  final anchor = index(viewed) <= index(current) ? viewed : current;
  final earliest = index((
    year: firstTransactionAt.year,
    month: firstTransactionAt.month,
  ));

  final window = <YearMonth>[];
  for (var back = months; back >= 1; back--) {
    final i = index(anchor) - back;
    if (i < earliest) continue;
    window.add((year: i ~/ 12, month: i % 12 + 1));
  }
  return window;
}

/// Suggestions from [monthlySpend]: one list of per-category expense totals
/// for each complete month in the window (an empty list is a month with no
/// spending, and still counts as a month).
///
/// A category's average is its total over the window divided by the number of
/// months in the window, so a category that was skipped in some months is
/// averaged down, not up. Categories in [excludeCategoryIds] (already
/// budgeted, archived, income-only) and categories averaging under
/// [floorPaise] are left out. The suggested cap is the true average rounded
/// up to [stepPaise]; it is worked out from the total, not from an already
/// truncated average, so a stray paise over a step still goes to the next
/// one. Largest first, at most [maxCount].
List<BudgetSuggestion> suggestBudgets({
  required List<List<CategorySpend>> monthlySpend,
  Set<int> excludeCategoryIds = const {},
  int floorPaise = suggestionFloorPaise,
  int stepPaise = suggestionStepPaise,
  int maxCount = suggestionMaxCount,
}) {
  final n = monthlySpend.length;
  if (n == 0) return const [];

  final totals = <int, int>{};
  final names = <int, CategorySpend>{};
  for (final month in monthlySpend) {
    for (final spend in month) {
      if (excludeCategoryIds.contains(spend.categoryId)) continue;
      if (spend.totalPaise <= 0) continue;
      totals.update(
        spend.categoryId,
        (sum) => sum + spend.totalPaise,
        ifAbsent: () => spend.totalPaise,
      );
      names[spend.categoryId] = spend;
    }
  }

  final suggestions = <BudgetSuggestion>[];
  totals.forEach((categoryId, total) {
    // average < floor  <=>  total < floor * n, kept exact in integers.
    if (total < floorPaise * n) return;
    final perStep = stepPaise * n;
    final steps = (total + perStep - 1) ~/ perStep; // ceil(total / (n*step))
    final category = names[categoryId]!;
    suggestions.add(
      BudgetSuggestion(
        categoryId: categoryId,
        categoryName: category.categoryName,
        categoryColor: category.categoryColor,
        averagePaise: total ~/ n,
        suggestedPaise: steps * stepPaise,
      ),
    );
  });

  suggestions.sort((a, b) {
    final bySuggested = b.suggestedPaise.compareTo(a.suggestedPaise);
    if (bySuggested != 0) return bySuggested;
    final byAverage = b.averagePaise.compareTo(a.averagePaise);
    return byAverage != 0
        ? byAverage
        : a.categoryName.compareTo(b.categoryName);
  });
  return suggestions.take(maxCount).toList();
}
