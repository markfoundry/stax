/// Picks the right drift [QueryExecutor] factory for the current platform
/// at compile time, so native builds never pull in web-only code (and vice
/// versa). See native.dart / web.dart / unsupported.dart for the actual
/// implementations - all three expose the same `QueryExecutor connect()`.
library;

export 'unsupported.dart'
    if (dart.library.ffi) 'native.dart'
    if (dart.library.js_interop) 'web.dart';
