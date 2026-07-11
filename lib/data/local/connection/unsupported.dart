import 'package:drift/drift.dart';

/// Fallback for any platform that's neither native (dart:ffi) nor web
/// (dart:js_interop) - never expected to run in practice, but conditional
/// exports require a default branch.
QueryExecutor connect() {
  throw UnsupportedError(
    'Stax has no drift connection for this platform (only Android and web '
    'are supported).',
  );
}
