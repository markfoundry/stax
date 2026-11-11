import 'package:flutter/foundation.dart';

import '../../data/local/daos/settings_repository.dart';
import '../capture_native/sms_capture_channel.dart';
import 'capture_service.dart';
import 'sms_parser.dart';

/// Moves queued native SMS into the Pending inbox. Only ever reads the queue
/// while the user has opted in, so a fresh install never touches it.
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

  /// Peeks, ingests, then acks once; concurrent callers share the same run.
  Future<IngestResult?> sync() => _inFlight ??= _run().whenComplete(() {
    _inFlight = null;
  });

  Future<IngestResult?> _run() async {
    try {
      // Before the opt-in check, so a disabled install is cleaned too.
      await service.purgeRawText();
      if (!(await settings.getSettings()).smsCaptureEnabled) return null;
      final entries = await channel.peekQueue();
      if (entries.isEmpty) return const IngestResult();
      final result = await service.ingest(entries.map(RawSms.fromMap).toList());
      // Only after ingest committed; a crash before this re-reads the same
      // entries next time and fingerprints drop the repeats.
      await channel.ackQueue(entries);
      return result;
    } catch (e) {
      debugPrint('CaptureSync.sync: failed (${e.runtimeType})');
      return null;
    }
  }
}
