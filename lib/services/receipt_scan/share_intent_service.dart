/// Picks the right `ShareIntentService` for the current platform at compile
/// time. The real implementation (share_intent_service_io.dart) and the
/// receipt-scan helpers it drives are dart:io-based, which breaks
/// `flutter build web` even if never called at runtime -
/// share_intent_service_stub.dart is a same-shaped no-op used there instead.
/// Both expose the same `ShareIntentService` class (constructor + `start()`
/// + `dispose()`).
library;

export 'share_intent_service_stub.dart'
    if (dart.library.io) 'share_intent_service_io.dart';
