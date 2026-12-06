import 'snapshot_store_stub.dart'
    if (dart.library.io) 'snapshot_store_io.dart'
    as platform;

/// Where safety snapshots live. A tiny seam so the restore logic is
/// testable without a real directory.
abstract class SnapshotStore {
  Future<void> write(String name, String content);

  /// Every stored file name.
  Future<List<String>> list();

  Future<void> delete(String name);

  /// Removes every stored file and the folder itself ("Erase all data").
  Future<void> deleteAll();

  /// Where [name] is, as text a person can look for (a file path on a phone).
  String pathOf(String name);
}

const _prefix = 'pre-restore-';
const _suffix = '.json';

/// `pre-restore-20261128-154502-123.json`; sorts by time as plain text.
String snapshotName(DateTime at) {
  String p(int v, int w) => v.toString().padLeft(w, '0');
  final t = at.toUtc();
  return '$_prefix${p(t.year, 4)}${p(t.month, 2)}${p(t.day, 2)}'
      '-${p(t.hour, 2)}${p(t.minute, 2)}${p(t.second, 2)}'
      '-${p(t.millisecond, 3)}$_suffix';
}

/// Deletes all but the newest [keep] safety snapshots. Files that are not
/// ours are left alone.
Future<void> pruneSnapshots(SnapshotStore store, {int keep = 2}) async {
  final ours = [
    for (final name in await store.list())
      if (name.startsWith(_prefix) && name.endsWith(_suffix)) name,
  ]..sort();
  for (final name in ours.take((ours.length - keep).clamp(0, ours.length))) {
    await store.delete(name);
  }
}

/// Paths of the newest [count] safety snapshots, newest first. For the
/// "could not open your data" screen, which tells the user where they are.
Future<List<String>> newestSnapshotPaths(
  SnapshotStore store, {
  int count = 2,
}) async {
  final ours = [
    for (final name in await store.list())
      if (name.startsWith(_prefix) && name.endsWith(_suffix)) name,
  ]..sort();
  return [for (final name in ours.reversed.take(count)) store.pathOf(name)];
}

/// The app-private store, or null on platforms without a filesystem (web).
Future<SnapshotStore?> openAppSnapshotStore() =>
    platform.openAppSnapshotStore();
