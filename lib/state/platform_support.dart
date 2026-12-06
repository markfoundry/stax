import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_service.dart';

/// Whether this build can schedule local notifications. The web build can't
/// (NotificationService no-ops there), so budget alerts and bill reminders
/// would be switches wired to nothing. A provider so tests can pose as web.
final notificationsSupportedProvider = Provider<bool>((ref) => !kIsWeb);

/// Asks Android whether Stax may show notifications, and asks the user for
/// the permission. Both are platform channels, so tests replace them.
typedef NotificationPermission = ({
  Future<bool> Function() isAllowed,
  Future<bool> Function() request,
});

final notificationPermissionProvider = Provider<NotificationPermission>(
  (ref) => (
    isAllowed: const NotificationService().areEnabled,
    request: const NotificationService().requestPermission,
  ),
);

/// Whether Android will actually show Stax's notifications. Settings reads
/// it so the alert and reminder switches never say On while the system is
/// blocking them. Re-read when the app comes back to the front (the user
/// may have just changed it in Android settings). When the answer cannot be
/// read it counts as allowed: no false alarm.
final notificationsAllowedProvider = FutureProvider<bool>((ref) async {
  try {
    return await ref.watch(notificationPermissionProvider).isAllowed();
  } catch (_) {
    return true;
  }
}, retry: (retryCount, error) => null);
