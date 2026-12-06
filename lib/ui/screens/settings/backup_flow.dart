import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/backup/backup_format.dart';
import '../../../services/backup/backup_restore_service.dart';
import '../../../state/backup_providers.dart';
import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../utils/sms_capture_switch.dart';
import '../../utils/formatters.dart';
import '../../widgets/confirm_dialog.dart';

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Shares a full JSON backup through the system share sheet and remembers
/// the time when the user picked a destination, which is what hides the Home
/// nudge. Closing the sheet without choosing records nothing.
Future<void> runBackupNow(BuildContext context, WidgetRef ref) async {
  try {
    final shared = await ref.read(backupSharerProvider)(
      ref.read(databaseProvider),
    );
    if (shared) await ref.read(backupStatusProvider.notifier).markBackedUp();
  } catch (e) {
    if (context.mounted) _toast(context, 'Backup failed: $e');
  }
}

/// Pick a backup, validate it, confirm, then replace everything on the
/// phone with it. Nothing is touched until the user confirms, and a failure
/// after that changes nothing either (see [BackupRestoreService.restore]).
///
/// No provider refresh is needed afterwards: every screen reads through
/// drift streams, which re-emit when the restore commits, and the home
/// widget, budget alert and bill reminder listeners in StaxApp hang off
/// those same streams.
Future<void> runRestoreFromBackup(BuildContext context, WidgetRef ref) async {
  final BackupData backup;
  try {
    final bytes = await ref.read(backupFilePickerProvider).pick();
    if (bytes == null) return;
    backup = BackupData.parse(bytes);
  } on BackupFormatException catch (e) {
    if (context.mounted) {
      await _showProblem(context, "Can't restore this file", e.message);
    }
    return;
  } catch (_) {
    if (context.mounted) _toast(context, 'Could not read that file');
    return;
  }
  if (!context.mounted) return;

  final confirmed = await showConfirmDialog(
    context,
    title: 'Replace everything on this phone with this backup?',
    message: backupSummary(
      backup,
      mentionsReviewQueue: kSmsCapture && ref.read(smsCaptureFeatureProvider),
    ),
    confirmLabel: 'Replace everything',
  );
  if (!confirmed || !context.mounted) return;

  try {
    final store = await ref.read(snapshotStoreProvider)();
    if (!context.mounted) return;
    await const BackupRestoreService().restore(
      database: ref.read(databaseProvider),
      backup: backup,
      snapshots: store,
    );
  } on BackupRestoreException catch (e) {
    if (context.mounted) {
      await _showProblem(context, 'Restore failed', e.message);
    }
    return;
  }
  if (context.mounted) _toast(context, 'Backup restored');
}

Future<void> _showProblem(BuildContext context, String title, String message) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

String _n(int count, String one, [String? many]) =>
    '$count ${count == 1 ? one : (many ?? '${one}s')}';

String _day(DateTime d) => '${d.day} ${monthShortName(d.month)} ${d.year}';

/// What the confirm dialog tells the user the backup holds.
///
/// [mentionsReviewQueue] adds the To review line; only builds with SMS
/// capture have that queue.
String backupSummary(BackupData b, {bool mentionsReviewQueue = kSmsCapture}) {
  final lines = <String>[
    if (b.exportedAt != null) 'Saved ${_day(b.exportedAt!.toLocal())}',
    _n(b.transactions.length, 'transaction'),
  ];
  final range = b.dateRange;
  if (range != null) {
    lines[lines.length - 1] += ', ${_day(range.first)} to ${_day(range.last)}';
  }
  lines.add(
    [
      _n(b.budgets.length, 'budget'),
      if (b.savingsGoals != null) _n(b.savingsGoals!.length, 'goal'),
      _n(b.recurringRules.length, 'recurring rule'),
    ].join(', '),
  );
  if (b.isLegacy) {
    lines.add(
      'This is an older backup. Tags, goals and settings are not in it and stay as they are.',
    );
  }
  lines.add('');
  if (!kIsWeb) {
    lines.add(
      'Your current data is saved to a safety copy on this phone first.',
    );
  }
  if (mentionsReviewQueue) {
    lines.add('Anything waiting in To review is cleared.');
  }
  return lines.join('\n');
}
