import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'snapshot_store.dart';

/// Plain files in one directory.
class DirectorySnapshotStore implements SnapshotStore {
  DirectorySnapshotStore(this.directory);

  final Directory directory;

  @override
  Future<void> write(String name, String content) async {
    await directory.create(recursive: true);
    await File(
      p.join(directory.path, name),
    ).writeAsString(content, flush: true);
  }

  @override
  Future<List<String>> list() async {
    if (!await directory.exists()) return const [];
    return [
      await for (final entry in directory.list())
        if (entry is File) p.basename(entry.path),
    ];
  }

  @override
  Future<void> delete(String name) async {
    final file = File(p.join(directory.path, name));
    if (await file.exists()) await file.delete();
  }

  @override
  String pathOf(String name) => p.join(directory.path, name);

  @override
  Future<void> deleteAll() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}

/// App-private documents directory, the same place the database lives.
Future<SnapshotStore?> openAppSnapshotStore() async {
  final docs = await getApplicationDocumentsDirectory();
  return DirectorySnapshotStore(Directory(p.join(docs.path, 'backups')));
}
