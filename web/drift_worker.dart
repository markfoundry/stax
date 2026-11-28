// Compiled to drift_worker.js (`dart compile js -O4 web/drift_worker.dart
// -o web/drift_worker.js`, matching the installed drift version) and served
// from web/. Runs in a shared/dedicated
// worker so AppDatabase's WasmDatabase.open (see
// lib/data/local/connection/web.dart) can talk to sqlite3.wasm off the main
// thread. Not part of the app's own lib/ - it's a separate compilation unit
// with its own entrypoint, same as drift's own documented setup.
import 'package:drift/wasm.dart';

void main() {
  WasmDatabase.workerMainForOpen();
}
