import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../data/local/daos/budget_repository.dart';
import '../data/local/daos/transaction_repository.dart';
import '../data/local/models/query_results.dart';
import '../state/transaction_providers.dart' show currentMonthKey;
import '../ui/utils/currency.dart';
import '../ui/utils/formatters.dart';

/// Pushes this month's numbers to the two Android home-screen widgets -
/// "This Month" ([ThisMonthWidgetProvider][kt-a]) and "Budget ring"
/// ([BudgetRingWidgetProvider][kt-b]) - via the home_widget plugin's
/// SharedPreferences bridge.
///
/// All currency/percent formatting happens here, reusing the exact same
/// [formatRupees]/[formatRupeesCompact] the in-app screens use, so the
/// native widget code never has to know about paise, rounding, or the ₹
/// symbol - it only ever displays strings this service already finished
/// formatting.
///
/// [kt-a]: android/app/src/main/kotlin/in/stax/stax/ThisMonthWidgetProvider.kt
/// [kt-b]: android/app/src/main/kotlin/in/stax/stax/BudgetRingWidgetProvider.kt
class HomeWidgetService {
  const HomeWidgetService();

  /// Must match the Kotlin AppWidgetProvider class names exactly - see
  /// [HomeWidget.updateWidget]'s `androidName` doc.
  static const _thisMonthProvider = 'ThisMonthWidgetProvider';
  static const _budgetRingProvider = 'BudgetRingWidgetProvider';

  /// Recomputes this month's spend/income/budget state directly from the
  /// repos (not from any cached Riverpod provider - this is called both
  /// before `runApp` in main() and from a provider listener, so it can't
  /// assume a [WidgetRef] is available) and pushes it to both widgets.
  ///
  /// The overall (categoryId == null) budget is the only one either widget
  /// shows - matching the home screen's hero card and the Budgets screen's
  /// ring, both of which are scoped to the overall monthly budget too.
  Future<void> sync({
    required TransactionRepository transactionRepository,
    required BudgetRepository budgetRepository,
    Currency currency = defaultCurrency,
  }) async {
    final month = currentMonthKey();

    final spentPaise = await transactionRepository.totalSpentForMonth(
      month.year,
      month.month,
    );
    final incomePaise = await transactionRepository.totalIncomeForMonth(
      month.year,
      month.month,
    );
    final budgets = await budgetRepository.budgetVsSpentForMonth(
      month.year,
      month.month,
    );

    BudgetVsSpent? overall;
    for (final b in budgets) {
      if (b.categoryId == null) {
        overall = b;
        break;
      }
    }

    final budgetPaise = overall?.budgetedPaise ?? 0;
    final hasBudget = budgetPaise > 0;
    // Clamped the same way the in-app ring clamps it (home_screen.dart's
    // _HeroCardContent): an over-budget month still shows a full ring/bar,
    // with the overage called out separately in the "left" text instead.
    final progress = hasBudget
        ? (spentPaise / budgetPaise).clamp(0.0, 1.0)
        : 0.0;
    final progressPct = (progress * 100).round();
    final isOverBudget = hasBudget && spentPaise > budgetPaise;
    // formatRupees/formatRupeesCompact take the absolute value, so this
    // reads correctly as either "left" (positive) or "over" (negative)
    // without needing to flip its sign here.
    final remainingPaise = budgetPaise - spentPaise;

    try {
      await Future.wait([
        HomeWidget.saveWidgetData<String>(
          'spent_this_month_text',
          formatRupees(spentPaise, currency: currency),
        ),
        // Not shown by either widget today, but computed and pushed for
        // parity with the repos this service is built on (totalIncomeForMonth)
        // in case a future widget wants it.
        HomeWidget.saveWidgetData<String>(
          'income_this_month_text',
          formatRupees(incomePaise, currency: currency),
        ),
        HomeWidget.saveWidgetData<int>('budget_progress_pct', progressPct),
        HomeWidget.saveWidgetData<bool>('over_budget', isOverBudget),
        HomeWidget.saveWidgetData<String>(
          'spent_vs_budget_text',
          hasBudget
              ? '$progressPct% of ${formatRupeesCompact(budgetPaise, currency: currency)}'
              : 'No budget set',
        ),
        HomeWidget.saveWidgetData<String>(
          'left_text',
          !hasBudget
              ? 'Set a monthly budget in Stax'
              : isOverBudget
              ? '${formatRupees(remainingPaise, currency: currency)} over budget'
              : '${formatRupees(remainingPaise, currency: currency)} left',
        ),
        HomeWidget.saveWidgetData<String>(
          'left_compact_text',
          !hasBudget
              ? 'No budget'
              : isOverBudget
              ? '${formatRupeesCompact(remainingPaise, currency: currency)} over'
              : '${formatRupeesCompact(remainingPaise, currency: currency)} left',
        ),
        HomeWidget.saveWidgetData<String>(
          'ring_percent_text',
          hasBudget ? '$progressPct%' : '—',
        ),
      ]);

      await Future.wait([
        HomeWidget.updateWidget(androidName: _thisMonthProvider),
        HomeWidget.updateWidget(androidName: _budgetRingProvider),
      ]);
    } on Exception catch (e) {
      // Widgets are a best-effort surface fed from the main app; a
      // transient platform-channel failure here should never crash the
      // app or block whatever change (a save, a budget edit) triggered it.
      debugPrint('HomeWidgetService.sync: failed to push widget data ($e)');
    }
  }
}
