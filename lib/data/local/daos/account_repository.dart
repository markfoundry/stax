import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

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

  Future<int> deleteAccount(int id) =>
      (delete(accounts)..where((a) => a.id.equals(id))).go();
}
