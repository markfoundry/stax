import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/backup/snapshot_store.dart';

/// Opens the system file picker for a backup (.json). Replaceable in tests,
/// since the real picker is a platform channel.
class BackupFilePicker {
  const BackupFilePicker();

  /// The picked file's bytes, or null if the user cancels. Same
  /// `withData: true` approach as the CSV import, so it works on web too.
  Future<Uint8List?> pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    return result?.files.single.bytes;
  }
}

final backupFilePickerProvider = Provider<BackupFilePicker>(
  (ref) => const BackupFilePicker(),
);

/// Where the pre-restore safety copy goes; null on web (no filesystem).
final snapshotStoreProvider = Provider<Future<SnapshotStore?> Function()>(
  (ref) => openAppSnapshotStore,
);
