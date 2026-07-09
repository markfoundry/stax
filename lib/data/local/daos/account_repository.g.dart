// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'account_repository.dart';

// ignore_for_file: type=lint
mixin _$AccountRepositoryMixin on DatabaseAccessor<AppDatabase> {
  $AccountsTable get accounts => attachedDatabase.accounts;
  AccountRepositoryManager get managers => AccountRepositoryManager(this);
}

class AccountRepositoryManager {
  final _$AccountRepositoryMixin _db;
  AccountRepositoryManager(this._db);
  $$AccountsTableTableManager get accounts =>
      $$AccountsTableTableManager(_db.attachedDatabase, _db.accounts);
}
