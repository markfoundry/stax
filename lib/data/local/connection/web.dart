import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

import 'storage_status.dart';

/// Web: sqlite compiled to WebAssembly, persisted via drift's own
/// OPFS/IndexedDB storage (best available is picked automatically - see
/// [WasmDatabaseResult.chosenImplementation] below). `web/sqlite3.wasm` and
/// `web/drift_worker.js` must be present and match the installed
/// sqlite3/drift package versions. When no persistent backend is available at
/// all, [storageIsVolatile] is set so the shell can warn that nothing is saved.
QueryExecutor connect() {
  return LazyDatabase(() async {
    final result = await WasmDatabase.open(
      databaseName: 'stax',
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );

    storageIsVolatile.value =
        result.chosenImplementation == WasmStorageImplementation.inMemory;

    if (result.missingFeatures.isNotEmpty) {
      // Best-effort logging only - drift already picked the best storage
      // backend the browser supports (see chosenImplementation), so a
      // missing feature here is never fatal.
      // ignore: avoid_print
      print(
        'AppDatabase (web): using ${result.chosenImplementation} due to '
        'missing browser features: ${result.missingFeatures}',
      );
    }

    return result.resolvedExecutor;
  });
}
