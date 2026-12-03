/// One id space for every local notification Stax posts. Android notification
/// ids are app-wide, not per channel, so the two kinds below must never land
/// on the same number: they used to sit at `10000 + budgetId` and
/// `20000 + ruleId`, which overlap as soon as an id passes 10000 (budget
/// 10001 and rule 1 both became 20001), and one would silently replace the
/// other.
///
/// Budget alerts take the even numbers and bill reminders the odd ones, from
/// a base well clear of the native SMS-capture notification (7301) and of the
/// old ranges.
const notificationIdBase = 1000000;

/// First id the old scheme could have used; anything pending in
/// [legacyNotificationIdFloor, notificationIdBase) came from it.
const legacyNotificationIdFloor = 10000;

int budgetAlertNotificationId(int budgetId) =>
    notificationIdBase + budgetId * 2;

int billReminderNotificationId(int ruleId) =>
    notificationIdBase + ruleId * 2 + 1;

bool isBillReminderNotificationId(int id) =>
    id >= notificationIdBase && id.isOdd;
