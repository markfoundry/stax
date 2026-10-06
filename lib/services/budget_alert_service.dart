import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local/models/query_results.dart';
import '../ui/utils/currency.dart';
import '../ui/utils/formatters.dart';
import 'notification_service.dart';

/// How far into a budget a snapshot falls, ordered so a later tier always
/// reads as "worse" than an earlier one - see [budgetAlertTierFor].
enum BudgetAlertTier {
  /// Under 80% spent - nothing worth a notification yet.
  none,

  /// 80%-99% spent.
  warn,

  /// Exactly 100% spent.
  full,

  /// More than 100% spent.
  over,
}

/// Pure threshold math: which [BudgetAlertTier] a budget-vs-spent snapshot
/// currently falls into. No I/O, no notification, no persistence - just the
/// 80% / 100% / over cutoffs - so this is unit testable with plain values.
BudgetAlertTier budgetAlertTierFor(BudgetVsSpent budget) {
  final budgeted = budget.budgetedPaise;
  if (budgeted <= 0) return BudgetAlertTier.none; // nothing set to cross
  final spent = budget.spentPaise;
  if (spent > budgeted) return BudgetAlertTier.over;
  if (spent == budgeted) return BudgetAlertTier.full;
  if (spent / budgeted >= 0.8) return BudgetAlertTier.warn;
  return BudgetAlertTier.none;
}

/// Watches every budget's spend-vs-cap and fires at most one notification
/// per budget whenever it crosses upward into a new [BudgetAlertTier] - 80%
/// used, then 100%, then over.
///
/// Dedupe is a per-budget "highest tier already notified" watermark kept in
/// shared_preferences (no new DB table needed): crossing into the *same*
/// tier again is a no-op, and the watermark also moves back down when spend
/// drops (e.g. an edited or deleted transaction), so a later re-crossing can
/// notify again instead of staying silent forever.
class BudgetAlertService {
  const BudgetAlertService();

  static const _keyPrefix = 'budget_alert_tier_';

  /// Notification ids are offset well clear of BillReminderService's range
  /// (see its own `_idOffset`) so the two features can never collide.
  static const _idOffset = 10000;

  /// Checks every budget-vs-spent row and notifies for whichever ones just
  /// crossed a new tier. Self-contained try/catch: shared_preferences and
  /// the notification plugin aren't wired up in every environment this can
  /// run from (e.g. widget tests), and a missed check is never worth
  /// crashing whatever triggered it (a transaction save, an app resume).
  /// [period] scopes the dedupe watermark to one month. This is load-bearing
  /// now that budgets carry forward: the same budget row stays in effect
  /// across months, so a watermark keyed on budgetId alone would remember
  /// "already alerted at 100%" from last month and stay silent for the whole
  /// of the next one.
  Future<void> checkBudgets({
    required List<BudgetVsSpent> budgets,
    required NotificationService notifications,
    required DateTime period,
    Currency currency = defaultCurrency,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final budget in budgets) {
        await _checkOne(budget, prefs, currency, notifications, period);
      }
    } catch (e) {
      debugPrint('BudgetAlertService.checkBudgets: skipped ($e)');
    }
  }

  Future<void> _checkOne(
    BudgetVsSpent budget,
    SharedPreferences prefs,
    Currency currency,
    NotificationService notifications,
    DateTime period,
  ) async {
    final tier = budgetAlertTierFor(budget);
    final month = '${period.year}-${period.month.toString().padLeft(2, '0')}';
    final key = '$_keyPrefix${budget.budgetId}_$month';
    final lastIndex = prefs.getInt(key) ?? BudgetAlertTier.none.index;
    if (tier.index == lastIndex) return;

    await prefs.setInt(key, tier.index);
    if (tier.index < lastIndex) return; // dropped back - rebase, no alert

    final copy = _copyFor(budget, tier, currency);
    await notifications.showNow(
      id: _idOffset + budget.budgetId,
      title: copy.title,
      body: copy.body,
      channel: NotificationService.budgetChannel,
    );
  }

  ({String title, String body}) _copyFor(
    BudgetVsSpent budget,
    BudgetAlertTier tier,
    Currency currency,
  ) {
    final name = budget.categoryName ?? 'Your overall budget';
    final capText = formatRupees(budget.budgetedPaise, currency: currency);
    switch (tier) {
      case BudgetAlertTier.warn:
        final pct = pctOf(budget.spentPaise, budget.budgetedPaise);
        return (
          title: 'Budget check-in',
          body: '$name is at $pct% of its $capText budget.',
        );
      case BudgetAlertTier.full:
        return (
          title: 'Budget fully used',
          body: '$name has hit its $capText budget for this month.',
        );
      case BudgetAlertTier.over:
        final overBy = formatRupees(
          budget.spentPaise - budget.budgetedPaise,
          currency: currency,
        );
        return (
          title: 'Over budget',
          body: '$name is $overBy over its $capText budget.',
        );
      case BudgetAlertTier.none:
        // _checkOne only reaches _copyFor once tier has crossed above
        // none, so this is unreachable outside a future refactor bug.
        throw StateError('budgetAlertTierFor.none should never notify');
    }
  }
}
