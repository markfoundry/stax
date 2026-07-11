import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Android/iOS/desktop: a lazily-opened file in the app's documents
/// directory, matching Stax's original (pre-web) connection exactly.
QueryExecutor connect() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'stax.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
