import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/services/notification_service.dart';

/// A fresh in-memory [AppDatabase] for a single test. [seed] mirrors the
/// constructor's `seedOnCreate`: pass true to also test the default
/// categories/accounts, false (default) for a blank slate so tests aren't
/// coupled to the seed data's exact contents.
AppDatabase openTestDatabase({bool seed = false}) {
  return AppDatabase(executor: NativeDatabase.memory(), seedOnCreate: seed);
}

/// Records the haptics the app fires, by `HapticFeedbackType` name
/// ("selectionClick", "lightImpact", "mediumImpact", "successNotification",
/// ...), oldest first. Call it at the top of a test; it stops recording when
/// the test ends. A haptic is fire-and-forget, so `pump()` once before
/// reading the list.
List<String> recordHaptics(WidgetTester tester) {
  final fired = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        fired.add((call.arguments as String).split('.').last);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return fired;
}

/// Records every call instead of touching the real flutter_local_notifications
/// plugin, which isn't wired up in a plain `flutter_test` environment - see
/// NotificationService's own doc comment on why every one of its methods is a
/// plain overridable instance method rather than a static one.
class RecordingNotificationService extends NotificationService {
  final List<({int id, String title, String body})> shown = [];
  final List<({int id, String title, String body, DateTime scheduledAt})>
  scheduled = [];
  final List<int> cancelled = [];

  /// What [pendingIds] reports; tests seed it to stand in for already
  /// scheduled notifications.
  final List<int> pending = [];

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required AndroidNotificationDetails channel,
  }) async {
    shown.add((id: id, title: title, body: body));
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required AndroidNotificationDetails channel,
  }) async {
    scheduled.add((id: id, title: title, body: body, scheduledAt: scheduledAt));
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    pending.remove(id);
  }

  @override
  Future<List<int>> pendingIds() async => List.of(pending);
}

/// [testWidgets] that always unmounts the tree at the end, pass or fail.
///
/// Drift's watch streams and Riverpod's timers are only released when the
/// widgets go. A test that unmounts on its last line skips that when an
/// expectation fails first, and the run then hangs until it is killed
/// instead of reporting the failure and moving on.
void testWidgetsThenUnmount(
  String description,
  WidgetTesterCallback body, {
  bool? skip,
}) => testWidgets(description, (tester) async {
  try {
    await body(tester);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}, skip: skip);
