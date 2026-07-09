// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'recurring_rule_repository.dart';

// ignore_for_file: type=lint
mixin _$RecurringRuleRepositoryMixin on DatabaseAccessor<AppDatabase> {
  $CategoriesTable get categories => attachedDatabase.categories;
  $AccountsTable get accounts => attachedDatabase.accounts;
  $RecurringRulesTable get recurringRules => attachedDatabase.recurringRules;
  RecurringRuleRepositoryManager get managers =>
      RecurringRuleRepositoryManager(this);
}

class RecurringRuleRepositoryManager {
  final _$RecurringRuleRepositoryMixin _db;
  RecurringRuleRepositoryManager(this._db);
  $$CategoriesTableTableManager get categories =>
      $$CategoriesTableTableManager(_db.attachedDatabase, _db.categories);
  $$AccountsTableTableManager get accounts =>
      $$AccountsTableTableManager(_db.attachedDatabase, _db.accounts);
  $$RecurringRulesTableTableManager get recurringRules =>
      $$RecurringRulesTableTableManager(
        _db.attachedDatabase,
        _db.recurringRules,
      );
}
