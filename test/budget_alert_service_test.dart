import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/services/budget_alert_service.dart';
import 'package:stax/services/notification_ids.dart';
import 'package:stax/ui/utils/currency.dart';

import 'test_utils.dart';

BudgetVsSpent _budget({
  int budgetId = 1,
  int? categoryId,
  String? categoryName,
  required int budgetedPaise,
  required int spentPaise,
}) => BudgetVsSpent(
  budgetId: budgetId,
  categoryId: categoryId,
  categoryName: categoryName,
  budgetedPaise: budgetedPaise,
  spentPaise: spentPaise,
);

void main() {
  group('budgetAlertTierFor', () {
    test('none under 80%', () {
      expect(
        budgetAlertTierFor(_budget(budgetedPaise: 10000, spentPaise: 7999)),
        BudgetAlertTier.none,
      );
    });

    test('warn from 80% up to (not including) 100%', () {
      expect(
        budgetAlertTierFor(_budget(budgetedPaise: 10000, spentPaise: 8000)),
        BudgetAlertTier.warn,
      );
      expect(
        budgetAlertTierFor(_budget(budgetedPaise: 10000, spentPaise: 9999)),
        BudgetAlertTier.warn,
      );
    });

    test('full at exactly 100%', () {
      expect(
        budgetAlertTierFor(_budget(budgetedPaise: 10000, spentPaise: 10000)),
        BudgetAlertTier.full,
      );
    });

    test('over above 100%', () {
      expect(
        budgetAlertTierFor(_budget(budgetedPaise: 10000, spentPaise: 10001)),
        BudgetAlertTier.over,
      );
    });

    test('none when no budget amount is set', () {
      expect(
        budgetAlertTierFor(_budget(budgetedPaise: 0, spentPaise: 500)),
        BudgetAlertTier.none,
      );
    });
  });

  group('BudgetAlertService.checkBudgets', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('notifies with the 80% copy on first crossing warn', () async {
      final notifications = RecordingNotificationService();
      await const BudgetAlertService().checkBudgets(
        budgets: [_budget(budgetId: 1, budgetedPaise: 10000, spentPaise: 8000)],
        notifications: notifications,
        period: DateTime(2026, 8),
      );

      expect(notifications.shown, hasLength(1));
      expect(notifications.shown.single.title, 'Budget check-in');
    });

    test('re-notifies in a new month for the same budget row', () async {
      // Budgets carry forward, so one row stays in effect across months.
      // A dedupe watermark keyed on budgetId alone would remember last
      // month's alert and stay silent for the whole of the next month.
      final notifications = RecordingNotificationService();
      const service = BudgetAlertService();
      final budget = _budget(
        budgetId: 7,
        budgetedPaise: 10000,
        spentPaise: 9000,
      );

      await service.checkBudgets(
        budgets: [budget],
        notifications: notifications,
        period: DateTime(2026, 8),
      );
      await service.checkBudgets(
        budgets: [budget],
        notifications: notifications,
        period: DateTime(2026, 9),
      );

      expect(notifications.shown, hasLength(2));
    });

    test(
      'does not re-notify the same tier on a second identical check',
      () async {
        final notifications = RecordingNotificationService();
        const service = BudgetAlertService();
        final budget = _budget(
          budgetId: 2,
          budgetedPaise: 10000,
          spentPaise: 8500,
        );

        await service.checkBudgets(
          budgets: [budget],
          notifications: notifications,
          period: DateTime(2026, 8),
        );
        await service.checkBudgets(
          budgets: [budget],
          notifications: notifications,
          period: DateTime(2026, 8),
        );

        expect(notifications.shown, hasLength(1)); // deduped
      },
    );

    test(
      'notifies again after dropping back and re-crossing the same tier',
      () async {
        final notifications = RecordingNotificationService();
        const service = BudgetAlertService();

        await service.checkBudgets(
          budgets: [
            _budget(budgetId: 3, budgetedPaise: 10000, spentPaise: 9000),
          ], // warn
          notifications: notifications,
          period: DateTime(2026, 8),
        );
        await service.checkBudgets(
          // spend dropped back under 80% (e.g. a transaction was deleted)
          budgets: [
            _budget(budgetId: 3, budgetedPaise: 10000, spentPaise: 4000),
          ],
          notifications: notifications,
          period: DateTime(2026, 8),
        );
        await service.checkBudgets(
          budgets: [
            _budget(budgetId: 3, budgetedPaise: 10000, spentPaise: 8200),
          ], // warn again
          notifications: notifications,
          period: DateTime(2026, 8),
        );

        expect(notifications.shown, hasLength(2));
      },
    );

    test(
      'jumping straight past 100% in one transaction fires only the over-budget alert',
      () async {
        final notifications = RecordingNotificationService();
        await const BudgetAlertService().checkBudgets(
          budgets: [
            _budget(budgetId: 4, budgetedPaise: 10000, spentPaise: 15000),
          ],
          notifications: notifications,
          period: DateTime(2026, 8),
        );

        expect(notifications.shown, hasLength(1));
        expect(notifications.shown.single.title, 'Over budget');
      },
    );

    test('checks each budget independently, keyed by budgetId', () async {
      final notifications = RecordingNotificationService();
      await const BudgetAlertService().checkBudgets(
        budgets: [
          _budget(
            budgetId: 10,
            categoryName: 'Food',
            budgetedPaise: 10000,
            spentPaise: 9000,
          ),
          _budget(
            budgetId: 11,
            categoryName: 'Transport',
            budgetedPaise: 5000,
            spentPaise: 1000,
          ),
        ],
        notifications: notifications,
        period: DateTime(2026, 8),
      );

      expect(notifications.shown, hasLength(1));
      expect(notifications.shown.single.id, budgetAlertNotificationId(10));
      expect(notifications.shown.single.body, contains('Food'));
    });

    test('formats amounts in the given currency', () async {
      final notifications = RecordingNotificationService();
      await const BudgetAlertService().checkBudgets(
        budgets: [
          _budget(budgetId: 5, budgetedPaise: 100000, spentPaise: 100000),
        ],
        notifications: notifications,
        period: DateTime(2026, 8),
        currency: const Currency(
          code: 'USD',
          symbol: '\$',
          name: 'US Dollar',
          grouping: CurrencyGrouping.western,
        ),
      );

      expect(notifications.shown.single.body, contains(r'$1,000'));
    });

    test('never notifies for a budget with no amount set', () async {
      final notifications = RecordingNotificationService();
      await const BudgetAlertService().checkBudgets(
        budgets: [_budget(budgetId: 6, budgetedPaise: 0, spentPaise: 500)],
        notifications: notifications,
        period: DateTime(2026, 8),
      );

      expect(notifications.shown, isEmpty);
    });
  });
}
