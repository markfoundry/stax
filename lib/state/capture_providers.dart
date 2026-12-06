import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/app_database.dart';
import '../services/capture/capture_service.dart';
import '../services/capture/capture_sync.dart';
import '../services/capture_native/sms_capture_channel.dart';
import '../utils/sms_capture_switch.dart';
import 'database_providers.dart';

/// Whether SMS capture is part of this build. Defaults to [kSmsCapture];
/// tests override it to cover both sides of the switch.
final smsCaptureFeatureProvider = Provider<bool>((ref) => kSmsCapture);

/// The privacy line under Profile and Settings, and the SMS-free wording
/// while the switch is off.
final privacyTaglineProvider = Provider<String>(
  (ref) => kSmsCapture && ref.watch(smsCaptureFeatureProvider)
      ? 'On-device only · SMS opt-in · no account · no ads'
      : 'On-device only · no account · no ads',
);

/// Both overridable in tests (fake service, fake channel).
final captureServiceProvider = Provider<CaptureService>(
  (ref) => CaptureService(ref.watch(databaseProvider)),
);

final smsCaptureChannelProvider = Provider<SmsCaptureChannel>(
  (ref) => const SmsCaptureChannel(),
);

final captureSyncProvider = Provider<CaptureSync>(
  (ref) => CaptureSync(
    service: ref.watch(captureServiceProvider),
    channel: ref.watch(smsCaptureChannelProvider),
    settings: ref.watch(settingsRepositoryProvider),
  ),
);

final pendingCapturesProvider = StreamProvider<List<PendingCapture>>(
  (ref) => ref.watch(captureServiceProvider).watchPending(),
);

final pendingCountProvider = StreamProvider<int>(
  (ref) => ref.watch(captureServiceProvider).watchPendingCount(),
);

final recentAutoAddedProvider = StreamProvider<List<PendingCapture>>(
  (ref) => ref.watch(captureServiceProvider).watchRecentAutoAdded(),
);

/// Only the Merchant rules screen reads it, so the query closes with it.
final merchantRulesProvider = StreamProvider.autoDispose<List<MerchantRule>>(
  (ref) => ref.watch(captureServiceProvider).watchRules(),
);

/// RECEIVE_SMS held; invalidate after returning from Auto-capture.
final smsPermissionProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(smsCaptureChannelProvider).hasReceivePermission(),
);
