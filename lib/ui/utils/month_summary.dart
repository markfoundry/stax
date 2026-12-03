import 'package:flutter/foundation.dart';

/// How a finished month ended against its overall budget.
enum MonthOutcome { noBudget, under, onBudget, over }

/// A closed month measured against its budget: what Home's hero and the
/// Budgets card show for a month that is over, in place of the "left to
/// spend", per-day and pace wording that only fits the month being lived.
/// Amounts are minor units.
@immutable
class PastMonthSummary {
  final int spent;

  /// The overall budget, 0 when none was set.
  final int budget;

  const PastMonthSummary({required this.spent, required this.budget});

  bool get hasBudget => budget > 0;

  /// Share of the budget spent (1.0 = all of it, above 1 when over). 0
  /// without a budget.
  double get used => hasBudget ? spent / budget : 0;

  /// Budget minus spend: positive = under, negative = over. 0 without a
  /// budget, where there is nothing to be under or over.
  int get difference => hasBudget ? budget - spent : 0;

  /// How far from the budget the month ended, always >= 0.
  int get margin => difference.abs();

  MonthOutcome get outcome {
    if (!hasBudget) return MonthOutcome.noBudget;
    if (difference > 0) return MonthOutcome.under;
    if (difference < 0) return MonthOutcome.over;
    return MonthOutcome.onBudget;
  }
}
