import 'package:flutter/foundation.dart';

/// The last home-widget tap URI (e.g. `stax://add`), set from main() and
/// consumed (reset to null) by AppShell. A plain notifier keeps the
/// home_widget plugin out of the widget tree and its tests.
final widgetLaunchUri = ValueNotifier<Uri?>(null);
