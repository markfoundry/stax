import 'package:stax/services/backup/snapshot_store.dart';

/// In-memory [SnapshotStore] for tests.
class MemorySnapshotStore implements SnapshotStore {
  final files = <String, String>{};

  @override
  Future<void> write(String name, String content) async =>
      files[name] = content;

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<void> delete(String name) async => files.remove(name);

  @override
  Future<void> deleteAll() async => files.clear();

  @override
  String pathOf(String name) => '/app/backups/$name';
}
