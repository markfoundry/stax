import 'package:flutter/foundation.dart';

/// True when the web database could only get in-memory storage (strict
/// private browsing, older Safari, locked-down browsers), so everything
/// entered is gone on reload. Set once by connection/web.dart when the
/// database opens; always false on native, where the file is on disk.
final ValueNotifier<bool> storageIsVolatile = ValueNotifier<bool>(false);
