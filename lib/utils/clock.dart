/// The app's one wall-clock read. Anything whose answer flips at a month or
/// day boundary (the current month, the midnight tick, recurring catch-up,
/// reminder scheduling) calls this instead of `DateTime.now()`, so a test
/// can stand on either side of a boundary without waiting for it.
DateTime Function() appNow = DateTime.now;
