import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';
import 'unique_name.dart';

part 'account_repository.g.dart';

@DriftAccessor(tables: [Accounts])
class AccountRepository extends DatabaseAccessor<AppDatabase>
    with _$AccountRepositoryMixin {
  AccountRepository(super.db);

  Future<int> create(AccountsCompanion entry) => into(accounts).insert(entry);

  Future<Account?> getById(int id) =>
      (select(accounts)..where((a) => a.id.equals(id))).getSingleOrNull();

  Future<List<Account>> getAll() =>
      (select(accounts)..orderBy([(a) => OrderingTerm.asc(a.name)])).get();

  Stream<List<Account>> watchAll() =>
      (select(accounts)..orderBy([(a) => OrderingTerm.asc(a.name)])).watch();

  Future<int> updateAccount(int id, AccountsCompanion entry) =>
      (update(accounts)..where((a) => a.id.equals(id))).write(entry);

  /// [create] that refuses a name another account already uses (ignoring case
  /// and surrounding whitespace). The plain [create] stays unchecked for
  /// seeding and restore.
  Future<int> createUnique(AccountsCompanion entry) => transaction(() async {
    await _requireFreeName(entry.name.value);
    return create(entry);
  });

  /// [updateAccount] that refuses a *changed* name another account already
  /// uses; a legacy duplicate can still be edited without renaming it.
  Future<int> updateAccountUnique(int id, AccountsCompanion entry) =>
      transaction(() async {
        if (entry.name.present) {
          final current = await getById(id);
          if (current != null &&
              nameKey(entry.name.value) != nameKey(current.name)) {
            await _requireFreeName(entry.name.value);
          }
        }
        return updateAccount(id, entry);
      });

  Future<void> _requireFreeName(String name) async {
    final key = nameKey(name);
    if ((await getAll()).any((a) => nameKey(a.name) == key)) {
      throw DuplicateNameException('account', name.trim());
    }
  }

  Future<int> deleteAccount(int id) =>
      (delete(accounts)..where((a) => a.id.equals(id))).go();
}
