import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import '../ui/utils/currency.dart';
import '../ui/utils/formatters.dart';
import '../utils/clock.dart';
import 'notification_ids.dart';
import 'notification_service.dart';

/// Schedules a local "due soon" notification for every active, expense-type
/// recurring rule, [leadDays] before its [RecurringRule.nextRunAt] - e.g.
/// "Rent is due tomorrow" for `leadDays == 1`.
///
/// Income-type rules (a recurring salary credit, say) are skipped: a "bill"
/// reminder is about something you owe, not something arriving.
///
/// Scheduling is idempotent rather than dedup-tracked like
/// BudgetAlertService's alerts: every call cancels a rule's previous
/// schedule before re-adding it, so calling this again after a rule
/// changes (a new amount, a pushed-out due date, a flipped `active`) always
/// converges to exactly one correct pending notification per rule - no
/// separate "already notified" marker needed.
class BillReminderService {
  const BillReminderService();

  static const _legacyClearedKey = 'bill_reminder_legacy_ids_cleared';

  /// Reschedules every rule in [rules] and cancels anything in
  /// [previousRuleIds] that's no longer present (a deleted rule) - pass the
  /// previous emission's rule ids when calling this from a stream listener
  /// so a deletion actually clears its old schedule instead of leaving it
  /// pending forever. Self-contained try/catch, same reasoning as
  /// BudgetAlertService.checkBudgets: the notification plugin isn't wired up
  /// in every environment this can run from, and a missed reschedule is
  /// never worth crashing whatever triggered it.
  Future<void> scheduleAll({
    required List<RecurringRule> rules,
    required int leadDays,
    required NotificationService notifications,
    Currency currency = defaultCurrency,
    Iterable<int>? previousRuleIds,
  }) async {
    await _cancelLegacyIdsOnce(notifications);
    try {
      final currentIds = <int>{};
      for (final rule in rules) {
        currentIds.add(rule.id);
        await _scheduleOne(rule, leadDays, currency, notifications);
      }
      if (previousRuleIds != null) {
        for (final oldId in previousRuleIds) {
          if (!currentIds.contains(oldId)) {
            await notifications.cancel(_idFor(oldId));
          }
        }
      }
    } catch (e) {
      debugPrint('BillReminderService.scheduleAll: skipped ($e)');
    }
  }

  /// Cancels every pending reminder, for the "reminders off" switch. Goes by
  /// what is actually scheduled rather than by the rules list, so a rule
  /// deleted while reminders were off can't leave one behind.
  Future<void> cancelAll(NotificationService notifications) async {
    await _cancelLegacyIdsOnce(notifications);
    try {
      for (final id in await notifications.pendingIds()) {
        if (isBillReminderNotificationId(id)) await notifications.cancel(id);
      }
    } catch (e) {
      debugPrint('BillReminderService.cancelAll: skipped ($e)');
    }
  }

  /// Reminders scheduled before the id scheme changed sit at
  /// `20000 + ruleId`, a number the new scheme no longer owns, so nothing
  /// would ever cancel or replace them and each would fire a second time
  /// next to its new twin. Clears whatever is still pending in that range,
  /// once.
  Future<void> _cancelLegacyIdsOnce(NotificationService notifications) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_legacyClearedKey) ?? false) return;
      for (final id in await notifications.pendingIds()) {
        if (id >= legacyNotificationIdFloor && id < notificationIdBase) {
          await notifications.cancel(id);
        }
      }
      await prefs.setBool(_legacyClearedKey, true);
    } catch (e) {
      debugPrint('BillReminderService: legacy id cleanup skipped ($e)');
    }
  }

  Future<void> _scheduleOne(
    RecurringRule rule,
    int leadDays,
    Currency currency,
    NotificationService notifications,
  ) async {
    final id = _idFor(rule.id);
    final fireAt = _fireAt(rule.nextRunAt, leadDays);
    final endAt = rule.endAt;
    // A rule resumed past its end date stays on but will never post again.
    final billable =
        rule.active &&
        rule.type == TransactionType.expense &&
        (endAt == null || !rule.nextRunAt.isAfter(endAt));

    if (!billable || !fireAt.isAfter(appNow())) {
      await notifications.cancel(id);
      return;
    }

    await notifications.cancel(id); // clear any stale schedule first
    await notifications.zonedSchedule(
      id: id,
      title: '${_displayName(rule)} is ${_dueLabel(leadDays)}',
      body:
          '${formatRupees(rule.amountPaise, currency: currency)} recurring payment',
      scheduledAt: fireAt,
      channel: NotificationService.billChannel,
    );
  }

  /// Hour a date-only reminder goes out. The recurring form only stores a
  /// date (midnight), and counting leadDays back from midnight would put the
  /// notification at 12:00 AM.
  static const _morningHour = 9;

  DateTime _fireAt(DateTime due, int leadDays) {
    final dateOnly = due.hour == 0 && due.minute == 0 && due.second == 0;
    if (!dateOnly) return due.subtract(Duration(days: leadDays));
    return DateTime(due.year, due.month, due.day - leadDays, _morningHour);
  }

  int _idFor(int ruleId) => billReminderNotificationId(ruleId);

  String _displayName(RecurringRule rule) {
    final payee = rule.payee?.trim();
    return (payee != null && payee.isNotEmpty) ? payee : 'A bill';
  }

  String _dueLabel(int leadDays) {
    if (leadDays <= 0) return 'due today';
    if (leadDays == 1) return 'due tomorrow';
    return 'due in $leadDays days';
  }
}
