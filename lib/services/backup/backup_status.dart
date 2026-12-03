import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

/// What the app remembers about backups, kept in SharedPreferences rather
/// than the database so it never touches the schema (and so a restore, which
/// replaces the database, cannot rewind it).
class BackupStatus {
  const BackupStatus({this.lastBackupAt, this.snoozedUntil});

  /// When a JSON backup was last saved or shared.
  final DateTime? lastBackupAt;

  /// The nudge stays hidden until this moment.
  final DateTime? snoozedUntil;
}

class BackupStatusStore {
  const BackupStatusStore();

  static const lastBackupKey = 'backup_last_at';
  static const snoozedUntilKey = 'backup_nudge_snoozed_until';

  /// Never throws: shared_preferences is not wired up in every environment
  /// (widget tests), and a missing value only means the card may show.
  Future<BackupStatus> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return BackupStatus(
        lastBackupAt: _read(prefs, lastBackupKey),
        snoozedUntil: _read(prefs, snoozedUntilKey),
      );
    } catch (e) {
      debugPrint('BackupStatusStore.load: unavailable (${e.runtimeType})');
      return const BackupStatus();
    }
  }

  Future<void> recordBackup(DateTime at) => _write(lastBackupKey, at);

  Future<void> snooze(DateTime until) => _write(snoozedUntilKey, until);

  DateTime? _read(SharedPreferences prefs, String key) {
    final value = prefs.get(key);
    return value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;
  }

  Future<void> _write(String key, DateTime at) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(key, at.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('BackupStatusStore.write: failed (${e.runtimeType})');
    }
  }
}
