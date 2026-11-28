import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether this build can schedule local notifications. The web build can't
/// (NotificationService no-ops there), so budget alerts and bill reminders
/// would be switches wired to nothing. A provider so tests can pose as web.
final notificationsSupportedProvider = Provider<bool>((ref) => !kIsWeb);
