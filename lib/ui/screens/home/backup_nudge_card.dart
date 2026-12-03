import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/backup/backup_nudge.dart';
import '../../../state/backup_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/type.dart';
import '../settings/backup_flow.dart';

/// "Back up your data" on Home, for someone with real data and no recent
/// backup (see [shouldShowBackupNudge]). "Not now" hides it for two weeks;
/// a shared backup hides it until the backup goes stale again.
class BackupNudgeCard extends ConsumerWidget {
  const BackupNudgeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(backupStatusProvider).value;
    final stats = ref.watch(transactionStatsProvider).value;
    if (status == null || stats == null) return const SizedBox.shrink();
    final show = shouldShowBackupNudge(
      now: DateTime.now(),
      lastBackupAt: status.lastBackupAt,
      snoozedUntil: status.snoozedUntil,
      txCount: stats.count,
      firstTxAt: stats.firstAt,
    );
    if (!show) return const SizedBox.shrink();

    final colors = context.colors;
    // Sits below the hero card, so the gap goes above it.
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: colors.line2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.save_alt_rounded, size: 20, color: colors.ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Back up your data',
                    style: AppType.headline.copyWith(color: colors.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Everything lives only on this phone. Save a backup file in '
              'case you lose or reset it.',
              style: AppType.secondary.copyWith(color: colors.ink2),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  TextButton(
                    key: const ValueKey('backup-nudge-dismiss-btn'),
                    onPressed: () =>
                        ref.read(backupStatusProvider.notifier).snoozeNudge(),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: colors.ink2,
                    ),
                    child: const Text('Not now'),
                  ),
                  FilledButton(
                    key: const ValueKey('backup-nudge-backup-btn'),
                    onPressed: () => runBackupNow(context, ref),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: colors.brand,
                      foregroundColor: colors.brandOn,
                    ),
                    child: const Text('Back up now'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
