/// Picks the right `HomeWidgetService` for the current platform at compile
/// time. `package:home_widget` imports `dart:io` internally, so the real
/// implementation (home_widget_service_io.dart) can't even be imported on
/// web without breaking the build - home_widget_service_stub.dart is a
/// same-shaped no-op used there instead. Both expose the same
/// `HomeWidgetService` class (const constructor + `sync(...)`).
library;

export 'home_widget_service_stub.dart'
    if (dart.library.io) 'home_widget_service_io.dart';
