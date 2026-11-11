import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;

import '../capture_native/sms_capture_channel.dart';
import 'capture_service.dart';
import 'sms_parser.dart';

/// How far back "Import last 90 days" reads.
const historyWindow = Duration(days: 90);

enum HistoryImportProblem { denied, busy, failed }

/// One import run: [result] when it ran, else [problem].
class HistoryImportOutcome {
  const HistoryImportOutcome(this.found, IngestResult this.result)
    : problem = null;
  const HistoryImportOutcome.problem(HistoryImportProblem this.problem)
    : found = 0,
      result = null;

  /// Bank-style SMS the inbox returned for the window.
  final int found;
  final IngestResult? result;
  final HistoryImportProblem? problem;
}

/// Asks for READ_SMS now, reads the inbox since [now] minus [historyWindow]
/// (native keeps alphanumeric senders only) and imports it into Pending.
/// Fingerprints make a re-run add nothing twice.
Future<HistoryImportOutcome> importSmsHistory({
  required SmsCaptureChannel channel,
  required CaptureService service,
  DateTime? now,
}) async {
  try {
    if (!await channel.requestReadPermission()) {
      return const HistoryImportOutcome.problem(HistoryImportProblem.denied);
    }
    final since = (now ?? DateTime.now()).subtract(historyWindow);
    final entries = await channel.readInbox(since.millisecondsSinceEpoch);
    final result = await service.importHistory(
      entries.map(RawSms.fromMap).toList(),
    );
    return HistoryImportOutcome(entries.length, result);
  } on PlatformException catch (e) {
    return HistoryImportOutcome.problem(switch (e.code) {
      'NO_PERMISSION' => HistoryImportProblem.denied,
      'BUSY' => HistoryImportProblem.busy,
      _ => HistoryImportProblem.failed,
    });
  } catch (e) {
    debugPrint('importSmsHistory: failed (${e.runtimeType})');
    return const HistoryImportOutcome.problem(HistoryImportProblem.failed);
  }
}
