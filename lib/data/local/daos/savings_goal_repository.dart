import 'dart:math';

import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'savings_goal_repository.g.dart';

@DriftAccessor(tables: [SavingsGoals])
class SavingsGoalRepository extends DatabaseAccessor<AppDatabase>
    with _$SavingsGoalRepositoryMixin {
  SavingsGoalRepository(super.db);

  Future<int> create(SavingsGoalsCompanion entry) =>
      into(savingsGoals).insert(entry);

  Future<SavingsGoal?> getById(int id) =>
      (select(savingsGoals)..where((g) => g.id.equals(id))).getSingleOrNull();

  Future<List<SavingsGoal>> getAll() => select(savingsGoals).get();

  Stream<List<SavingsGoal>> watchAll() => select(savingsGoals).watch();

  Future<int> updateGoal(int id, SavingsGoalsCompanion entry) =>
      (update(savingsGoals)..where((g) => g.id.equals(id))).write(entry);

  Future<int> deleteGoal(int id) =>
      (delete(savingsGoals)..where((g) => g.id.equals(id))).go();

  /// Adds [deltaPaise] to a goal's saved amount (negative to withdraw), never
  /// below zero: withdrawing more than is saved empties the goal.
  /// Reads the current value first since a drift update can't reference the
  /// column it's writing in the same statement - mirrors how
  /// [AppDatabase]'s recurring rule repository advances its own running
  /// state. No-ops if [id] doesn't exist.
  Future<int> addToSaved(int id, int deltaPaise) => transaction(() async {
    final goal = await getById(id);
    if (goal == null) return 0;
    return updateGoal(
      id,
      SavingsGoalsCompanion(
        savedPaise: Value(max(0, goal.savedPaise + deltaPaise)),
      ),
    );
  });
}
