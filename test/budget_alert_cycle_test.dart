import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/services/budget_alert_service.dart';

import 'test_utils.dart';

BudgetVsSpent _b(int budgeted, int spent, {int id = 1}) => BudgetVsSpent(
  budgetId: id,
  categoryId: null,
  categoryName: null,
  budgetedPaise: budgeted,
  spentPaise: spent,
);

void main() {
  late RecordingNotificationService notifications;
  const service = BudgetAlertService();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notifications = RecordingNotificationService();
  });

  Future<void> check(
    BudgetVsSpent budget, {
    DateTime? period,
    int times = 1,
  }) async {
    for (var i = 0; i < times; i++) {
      await service.checkBudgets(
        budgets: [budget],
        notifications: notifications,
        period: period ?? DateTime(2026, 11),
      );
    }
  }

  test(
    '80%, 100% and over each fire once in a month, however often it checks',
    () async {
      await check(_b(100000, 79999), times: 3);
      expect(notifications.shown, isEmpty);
      await check(_b(100000, 80000), times: 3);
      expect(notifications.shown, hasLength(1));
      await check(_b(100000, 100000), times: 3);
      expect(notifications.shown, hasLength(2));
      await check(_b(100000, 100001), times: 3);
      expect(notifications.shown, hasLength(3));
      expect(notifications.shown.map((n) => n.title), [
        'Budget check-in',
        'Budget fully used',
        'Over budget',
      ]);
    },
  );

  test('the same budget row alerts again in the next month', () async {
    await check(_b(100000, 90000), period: DateTime(2026, 11));
    await check(_b(100000, 90000), period: DateTime(2026, 12));
    expect(notifications.shown, hasLength(2));
    // And a rollover across the year end.
    await check(_b(100000, 90000), period: DateTime(2027, 1));
    expect(notifications.shown, hasLength(3));
  });

  test('raising the budget re-arms the alerts', () async {
    await check(_b(100000, 90000));
    expect(notifications.shown, hasLength(1));

    // Edited upward: 90% of the old cap is 45% of the new one.
    await check(_b(200000, 90000));
    expect(notifications.shown, hasLength(1), reason: 'nothing to say yet');

    // Spending on to 85% of the new cap crosses 80% again.
    await check(_b(200000, 170000));
    expect(notifications.shown, hasLength(2));
  });

  test('a burst of overlapping checks sends one notification', () async {
    await Future.wait([for (var i = 0; i < 5; i++) check(_b(100000, 85000))]);
    expect(notifications.shown, hasLength(1));
  });

  test(
    'a budget that was removed after alerting is simply not checked',
    () async {
      await check(_b(100000, 90000));
      await service.checkBudgets(
        budgets: const [],
        notifications: notifications,
        period: DateTime(2026, 11),
      );
      expect(notifications.shown, hasLength(1));
    },
  );
}
