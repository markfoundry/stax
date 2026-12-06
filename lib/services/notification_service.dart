import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Thin wrapper around flutter_local_notifications: init, permission
/// request, an immediate "show now" call, and a one-shot "fire at this
/// instant" scheduler. Every notification here is local-only - no server,
/// no push service - so a failure anywhere in this class should never take
/// down whatever caller triggered it (see BudgetAlertService/
/// BillReminderService, which wrap their calls into this in their own
/// try/catch for exactly that reason).
///
/// Every method is a plain overridable instance method (not static) so
/// tests can subclass this and record calls instead of touching the real
/// plugin, which isn't set up to run outside a real Android/iOS host.
class NotificationService {
  const NotificationService();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// Overall/category budget threshold alerts (80% / 100% / over) - see
  /// BudgetAlertService.
  static const budgetChannel = AndroidNotificationDetails(
    'budget_alerts',
    'Budget alerts',
    channelDescription:
        'Alerts when a budget crosses 80%, hits 100%, or goes over',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// Upcoming recurring-bill reminders - see BillReminderService.
  static const billChannel = AndroidNotificationDetails(
    'bill_reminders',
    'Bill reminders',
    channelDescription: 'A heads-up before a recurring bill is due',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// Loads the timezone database and wires up the platform plugin. Safe to
  /// call more than once - main() calls it once at startup and nothing
  /// else needs to.
  ///
  /// No-ops on web: local notifications aren't wired up there for this
  /// first web version (no service worker/permission flow yet), so every
  /// other method on this class below also bails out via [kIsWeb] rather
  /// than touching a plugin that was never initialized.
  Future<void> init() async {
    if (kIsWeb) return;
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  /// Android 13+ (API 33) requires this explicit runtime grant before any
  /// notification can show; a no-op returning true on older Android and on
  /// any platform this plugin doesn't recognize (there's only an Android
  /// build of Stax today - see NotificationService's own doc comment).
  Future<bool> requestPermission() async {
    if (kIsWeb) return true;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    return await android.requestNotificationsPermission() ?? false;
  }

  /// Whether Android will show this app's notifications at all (the
  /// runtime permission on Android 13+, the app-level switch before that).
  /// True where the question does not apply.
  Future<bool> areEnabled() async {
    if (kIsWeb) return true;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    return await android.areNotificationsEnabled() ?? true;
  }

  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required AndroidNotificationDetails channel,
  }) {
    if (kIsWeb) return Future.value();
    return _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: channel),
    );
  }

  /// Schedules a one-shot notification for the exact instant [scheduledAt].
  /// A [scheduledAt] that's already passed is skipped rather than handed to
  /// the plugin (which throws for a past date) - callers derive this from
  /// data (a due date minus a lead time) that can legitimately already be
  /// in the past.
  ///
  /// Uses `inexactAllowWhileIdle` deliberately: exact-to-the-minute delivery
  /// needs the user to separately grant Android 12+'s "alarms & reminders"
  /// permission, which is more ceremony than a day-ahead bill nudge is
  /// worth. [tz.local] is left at the timezone package's UTC default rather
  /// than resolved to the device's real zone (this app has no native-
  /// timezone-lookup plugin) - harmless here because a one-shot schedule
  /// (no `matchDateTimeComponents` recurrence) only needs `TZDateTime.from`
  /// to preserve the exact instant, which it does regardless of which
  /// [Location] it's given; the named zone only matters for computing
  /// recurring "next occurrence" wall-clock times, which this app never asks
  /// the plugin to do.
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required AndroidNotificationDetails channel,
  }) {
    if (kIsWeb) return Future.value();
    if (!scheduledAt.isAfter(DateTime.now())) return Future.value();
    return _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(scheduledAt, tz.local),
      notificationDetails: NotificationDetails(android: channel),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> cancel(int id) {
    if (kIsWeb) return Future.value();
    return _plugin.cancel(id: id);
  }

  /// Ids of every notification scheduled but not yet delivered.
  Future<List<int>> pendingIds() async {
    if (kIsWeb) return const [];
    final pending = await _plugin.pendingNotificationRequests();
    return [for (final request in pending) request.id];
  }
}
