import 'package:drift/native.dart';
import 'package:stax/data/local/app_database.dart';

/// A fresh in-memory [AppDatabase] for a single test. [seed] mirrors the
/// constructor's `seedOnCreate`: pass true to also test the default
/// categories/accounts, false (default) for a blank slate so tests aren't
/// coupled to the seed data's exact contents.
AppDatabase openTestDatabase({bool seed = false}) {
  return AppDatabase(executor: NativeDatabase.memory(), seedOnCreate: seed);
}
