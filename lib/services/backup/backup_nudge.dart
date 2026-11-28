/// Fewer transactions than this and there is little to lose yet.
const backupNudgeMinTransactions = 10;

/// A brand new user gets this long before the first nudge.
const backupNudgeFirstGrace = Duration(days: 7);

/// A backup older than this counts as stale.
const backupNudgeStaleAfter = Duration(days: 30);

/// How long "Not now" hides the card.
const backupNudgeSnooze = Duration(days: 14);

/// Whether Home should show the "Back up your data" card.
///
/// Only a JSON backup counts as [lastBackupAt]; a CSV export is too weak a
/// signal (it cannot rebuild the app) and is deliberately not recorded.
bool shouldShowBackupNudge({
  required DateTime now,
  required DateTime? lastBackupAt,
  required DateTime? snoozedUntil,
  required int txCount,
  required DateTime? firstTxAt,
}) {
  if (txCount < backupNudgeMinTransactions) return false;
  if (snoozedUntil != null && now.isBefore(snoozedUntil)) return false;
  if (lastBackupAt != null) {
    return now.difference(lastBackupAt) > backupNudgeStaleAfter;
  }
  return firstTxAt != null && now.difference(firstTxAt) > backupNudgeFirstGrace;
}
