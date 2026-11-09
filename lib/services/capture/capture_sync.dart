import 'package:flutter/foundation.dart';

import '../../data/local/daos/settings_repository.dart';
import '../capture_native/sms_capture_channel.dart';
import 'capture_service.dart';
import 'sms_parser.dart';

/// Moves queued native SMS into the Pending inbox. Only ever drains while
/// the user has opted in, so a fresh install never touches the queue.
class CaptureSync {
  CaptureSync({
    required this.service,
    required this.channel,
    required this.settings,
  });

  final CaptureService service;
  final SmsCaptureChannel channel;
  final SettingsRepository settings;
  Future<IngestResult?>? _inFlight;

  /// Re-asserts the native flag from the saved setting (app start).
  Future<void> reassertEnabled() async {
    try {
      final enabled = (await settings.getSettings()).smsCaptureEnabled;
      await channel.setEnabled(enabled);
    } catch (e) {
      debugPrint('CaptureSync.reassertEnabled: failed (${e.runtimeType})');
    }
  }

  /// Drains and ingests once; concurrent callers share the same run.
  Future<IngestResult?> sync() => _inFlight ??= _run().whenComplete(() {
    _inFlight = null;
  });

  Future<IngestResult?> _run() async {
    try {
      if (!(await settings.getSettings()).smsCaptureEnabled) return null;
      final entries = await channel.drainQueue();
      if (entries.isEmpty) return const IngestResult();
      // drainQueue has no ack: ingest is the very next call.
      return await service.ingest(entries.map(RawSms.fromMap).toList());
    } catch (e) {
      debugPrint('CaptureSync.sync: failed (${e.runtimeType})');
      return null;
    }
  }
}
