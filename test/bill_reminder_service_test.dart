import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/bill_reminder_service.dart';
import 'package:stax/services/notification_ids.dart';

import 'test_utils.dart';

RecurringRule _rule({
  int id = 1,
  int amountPaise = 120000,
  TransactionType type = TransactionType.expense,
  String? payee = 'Rent',
  DateTime? nextRunAt,
  bool active = true,
}) => RecurringRule(
  id: id,
  amountPaise: amountPaise,
  type: type,
  categoryId: 1,
  accountId: null,
  payee: payee,
  note: null,
  frequency: RecurringFrequency.monthly,
  interval: 1,
  nextRunAt: nextRunAt ?? DateTime.now().add(const Duration(days: 5)),
  endAt: null,
  active: active,
);

void main() {
  group('BillReminderService.scheduleAll', () {
    test(
      'schedules an active expense rule leadDays before it is due',
      () async {
        final notifications = RecordingNotificationService();
        final nextRunAt = DateTime.now().add(const Duration(days: 3));

        await const BillReminderService().scheduleAll(
          rules: [_rule(id: 1, payee: 'Rent', nextRunAt: nextRunAt)],
          leadDays: 1,
          notifications: notifications,
        );

        expect(notifications.scheduled, hasLength(1));
        final call = notifications.scheduled.single;
        expect(call.id, billReminderNotificationId(1));
        expect(call.title, 'Rent is due tomorrow');
        expect(call.scheduledAt, nextRunAt.subtract(const Duration(days: 1)));
      },
    );

    test(
      'skips income-type rules (a bill is something owed, not received)',
      () async {
        final notifications = RecordingNotificationService();
        await const BillReminderService().scheduleAll(
          rules: [
            _rule(
              id: 2,
              type: TransactionType.income,
              nextRunAt: DateTime.now().add(const Duration(days: 3)),
            ),
          ],
          leadDays: 1,
          notifications: notifications,
        );

        expect(notifications.scheduled, isEmpty);
        expect(
          notifications.cancelled,
          contains(billReminderNotificationId(2)),
        );
      },
    );

    test('skips an inactive rule and cancels any stale schedule', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [
          _rule(
            id: 3,
            active: false,
            nextRunAt: DateTime.now().add(const Duration(days: 3)),
          ),
        ],
        leadDays: 1,
        notifications: notifications,
      );

      expect(notifications.scheduled, isEmpty);
      expect(notifications.cancelled, contains(billReminderNotificationId(3)));
    });

    test('skips a rule whose lead time has already passed', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        // due in 2 hours, but a 1-day lead time means the reminder instant
        // is already 22 hours in the past.
        rules: [
          _rule(id: 4, nextRunAt: DateTime.now().add(const Duration(hours: 2))),
        ],
        leadDays: 1,
        notifications: notifications,
      );

      expect(notifications.scheduled, isEmpty);
    });

    test('falls back to a generic name when payee is blank', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [
          _rule(
            id: 5,
            payee: null,
            nextRunAt: DateTime.now().add(const Duration(days: 3)),
          ),
        ],
        leadDays: 1,
        notifications: notifications,
      );

      expect(notifications.scheduled.single.title, 'A bill is due tomorrow');
    });

    test('due-in-N-days copy for a lead time longer than a day', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [
          _rule(
            id: 6,
            payee: 'Netflix',
            nextRunAt: DateTime.now().add(const Duration(days: 10)),
          ),
        ],
        leadDays: 4,
        notifications: notifications,
      );

      expect(notifications.scheduled.single.title, 'Netflix is due in 4 days');
    });

    test('due-today copy when leadDays is 0', () async {
      final notifications = RecordingNotificationService();
      await const BillReminderService().scheduleAll(
        rules: [
          _rule(
            id: 9,
            payee: 'Netflix',
            nextRunAt: DateTime.now().add(const Duration(days: 1)),
          ),
        ],
        leadDays: 0,
        notifications: notifications,
      );

      expect(notifications.scheduled.single.title, 'Netflix is due today');
    });

    test(
      'cancels a rule that disappeared from the previous emission',
      () async {
        final notifications = RecordingNotificationService();
        await const BillReminderService().scheduleAll(
          rules: [],
          leadDays: 1,
          notifications: notifications,
          previousRuleIds: [7],
        );

        expect(notifications.cancelled, [billReminderNotificationId(7)]);
      },
    );

    test(
      'reschedules by cancelling the old id before adding the new one',
      () async {
        final notifications = RecordingNotificationService();
        await const BillReminderService().scheduleAll(
          rules: [
            _rule(
              id: 8,
              nextRunAt: DateTime.now().add(const Duration(days: 3)),
            ),
          ],
          leadDays: 1,
          notifications: notifications,
        );

        expect(notifications.cancelled, [billReminderNotificationId(8)]);
        expect(notifications.scheduled, hasLength(1));
      },
    );
  });
}
