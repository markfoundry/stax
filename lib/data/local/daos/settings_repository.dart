import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'settings_repository.g.dart';

@DriftAccessor(tables: [Settings])
class SettingsRepository extends DatabaseAccessor<AppDatabase>
    with _$SettingsRepositoryMixin {
  SettingsRepository(super.db);

  Future<AppSettings> getSettings() =>
      (select(settings)..where((s) => s.id.equals(1))).getSingle();

  Future<AppSettings?> getSettingsOrNull() =>
      (select(settings)..where((s) => s.id.equals(1))).getSingleOrNull();

  Stream<AppSettings> watchSettings() =>
      (select(settings)..where((s) => s.id.equals(1))).watchSingle();

  Future<int> updateSettings(SettingsCompanion entry) =>
      (update(settings)..where((s) => s.id.equals(1))).write(entry);

  /// Inserts the fixed id=1 row with schema defaults if it's missing.
  /// onCreate/onUpgrade already do this on every real install - this is a
  /// safety net for anything (tests included) that ends up without it.
  Future<AppSettings> ensureDefaultRow() async {
    final existing = await getSettingsOrNull();
    if (existing != null) return existing;
    await into(settings).insert(SettingsCompanion.insert(id: const Value(1)));
    return getSettings();
  }
}
