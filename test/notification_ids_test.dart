import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/bill_reminder_service.dart';
import 'package:stax/services/notification_ids.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

RecurringRule _rule(int id, {DateTime? nextRunAt}) => RecurringRule(
  id: id,
  amountPaise: 50000,
  type: TransactionType.expense,
  categoryId: 1,
  accountId: null,
  payee: 'Rent',
  note: null,
  frequency: RecurringFrequency.monthly,
  interval: 1,
  nextRunAt: nextRunAt ?? DateTime.now().add(const Duration(days: 5)),
  endAt: null,
  active: true,
);

void main() {
  group('notification ids', () {
    test('no budget alert shares an id with any bill reminder', () {
      final budget = {
        for (var i = 0; i <= 60000; i++) budgetAlertNotificationId(i),
      };
      final bill = {
        for (var i = 0; i <= 60000; i++) billReminderNotificationId(i),
      };
      expect(budget.intersection(bill), isEmpty);
      expect(budget, hasLength(60001));
      expect(bill, hasLength(60001));
    });

    test('the pairs that used to collide are apart', () {
      // 10000 + 10001 == 20000 + 1 under the old scheme.
      expect(
        budgetAlertNotificationId(10001),
        isNot(billReminderNotificationId(1)),
      );
    });

    test('stay clear of the native SMS notification and the old ranges', () {
      const smsCaptureId = 7301;
      for (final id in [0, 1, 9999, 10001, 123456]) {
        expect(budgetAlertNotificationId(id), greaterThan(smsCaptureId));
        expect(billReminderNotificationId(id), greaterThanOrEqualTo(1000000));
      }
    });

    test('a bill id is told from a budget id', () {
      expect(isBillReminderNotificationId(billReminderNotificationId(5)), true);
      expect(isBillReminderNotificationId(budgetAlertNotificationId(5)), false);
      expect(isBillReminderNotificationId(20005), false);
    });

    test('ids stay inside a signed 32-bit int for any sane row id', () {
      expect(billReminderNotificationId(100000000), lessThan(1 << 31));
    });
  });

  group('reminders scheduled by the old id scheme', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('are cancelled once, and only the old range', () async {
      final notifications = RecordingNotificationService()
        ..pending.addAll([20001, 20002, 7301, billReminderNotificationId(9)]);

      await const BillReminderService().scheduleAll(
        rules: [_rule(1)],
        leadDays: 1,
        notifications: notifications,
      );

      expect(notifications.cancelled, containsAll([20001, 20002]));
      expect(notifications.cancelled, isNot(contains(7301)));
      expect(
        notifications.cancelled,
        isNot(contains(billReminderNotificationId(9))),
      );

      // A second pass has nothing legacy left and must not re-scan.
      notifications.cancelled.clear();
      notifications.pending.add(20003);
      await const BillReminderService().scheduleAll(
        rules: [_rule(1)],
        leadDays: 1,
        notifications: notifications,
      );
      expect(notifications.cancelled, isNot(contains(20003)));
    });

    test(
      'cancelAll clears reminders only, never budget or capture ids',
      () async {
        final notifications = RecordingNotificationService()
          ..pending.addAll([
            billReminderNotificationId(1),
            billReminderNotificationId(40),
            budgetAlertNotificationId(1),
            7301,
          ]);

        await const BillReminderService().cancelAll(notifications);

        expect(notifications.cancelled.toSet(), {
          billReminderNotificationId(1),
          billReminderNotificationId(40),
        });
      },
    );
  });

  group('bill reminder timing', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      appNow = () => DateTime(2027, 2, 1, 8);
    });
    tearDown(() => appNow = DateTime.now);

    test('lead days count back from the clamped due date', () async {
      // A 31st rule sitting on Feb 28: the reminder is for the 28th.
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [_rule(1, nextRunAt: DateTime(2027, 2, 28))],
        leadDays: 2,
        notifications: notifications,
      );
      expect(
        notifications.scheduled.single.scheduledAt,
        DateTime(2027, 2, 26, 9),
      );
    });

    test('a reminder crossing a month start lands in the old month', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [_rule(1, nextRunAt: DateTime(2027, 3, 1))],
        leadDays: 3,
        notifications: notifications,
      );
      expect(
        notifications.scheduled.single.scheduledAt,
        DateTime(2027, 2, 26, 9),
      );
    });

    test('a date-only bill is reminded at 9 AM, not at midnight', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [_rule(1, nextRunAt: DateTime(2027, 2, 20))],
        leadDays: 1,
        notifications: notifications,
      );
      expect(
        notifications.scheduled.single.scheduledAt,
        DateTime(2027, 2, 19, 9),
      );
    });

    test('a 9 AM slot that already passed schedules nothing', () async {
      appNow = () => DateTime(2027, 2, 19, 10);
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [_rule(1, nextRunAt: DateTime(2027, 2, 20))],
        leadDays: 1,
        notifications: notifications,
      );
      expect(notifications.scheduled, isEmpty);
    });

    test('a rule resumed past its end date gets no reminder', () async {
      final notifications = RecordingNotificationService();
      final ended = RecurringRule(
        id: 1,
        amountPaise: 50000,
        type: TransactionType.expense,
        categoryId: 1,
        accountId: null,
        payee: 'Gym',
        note: null,
        frequency: RecurringFrequency.monthly,
        interval: 1,
        nextRunAt: DateTime(2027, 3, 15),
        endAt: DateTime(2027, 2, 15),
        active: true,
      );
      await const BillReminderService().scheduleAll(
        rules: [ended],
        leadDays: 1,
        notifications: notifications,
      );
      expect(notifications.scheduled, isEmpty);
    });

    test(
      'a paid bill is rescheduled for its next date, not left on the old one',
      () async {
        final notifications = RecordingNotificationService();
        await const BillReminderService().scheduleAll(
          rules: [_rule(1, nextRunAt: DateTime(2027, 3, 31))],
          leadDays: 1,
          notifications: notifications,
        );
        expect(
          notifications.scheduled.single.scheduledAt,
          DateTime(2027, 3, 30, 9),
        );
        expect(
          notifications.cancelled,
          contains(billReminderNotificationId(1)),
          reason: 'the previous schedule is cleared first',
        );
      },
    );
  });
}
