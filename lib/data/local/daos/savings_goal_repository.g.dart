// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'savings_goal_repository.dart';

// ignore_for_file: type=lint
mixin _$SavingsGoalRepositoryMixin on DatabaseAccessor<AppDatabase> {
  $SavingsGoalsTable get savingsGoals => attachedDatabase.savingsGoals;
  SavingsGoalRepositoryManager get managers =>
      SavingsGoalRepositoryManager(this);
}

class SavingsGoalRepositoryManager {
  final _$SavingsGoalRepositoryMixin _db;
  SavingsGoalRepositoryManager(this._db);
  $$SavingsGoalsTableTableManager get savingsGoals =>
      $$SavingsGoalsTableTableManager(_db.attachedDatabase, _db.savingsGoals);
}
