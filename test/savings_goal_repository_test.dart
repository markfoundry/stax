import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  test(
    'create + getById round-trips a goal, savedPaise defaults to 0',
    () async {
      db = openTestDatabase();

      final id = await db.savingsGoalRepository.create(
        SavingsGoalsCompanion.insert(
          name: 'New laptop',
          targetPaise: 8000000,
          color: '#FF7043',
          icon: 'laptop',
        ),
      );

      final goal = await db.savingsGoalRepository.getById(id);

      expect(goal, isNotNull);
      expect(goal!.name, 'New laptop');
      expect(goal.targetPaise, 8000000);
      expect(goal.savedPaise, 0);
      expect(goal.deadline, isNull);
    },
  );

  test('getAll and watchAll return every goal', () async {
    db = openTestDatabase();

    await db.savingsGoalRepository.create(
      SavingsGoalsCompanion.insert(
        name: 'Trip',
        targetPaise: 500000,
        color: '#42A5F5',
        icon: 'flight',
      ),
    );
    await db.savingsGoalRepository.create(
      SavingsGoalsCompanion.insert(
        name: 'Laptop',
        targetPaise: 8000000,
        color: '#FF7043',
        icon: 'laptop',
      ),
    );

    expect(await db.savingsGoalRepository.getAll(), hasLength(2));
    expect(await db.savingsGoalRepository.watchAll().first, hasLength(2));
  });

  test('updateGoal and deleteGoal work', () async {
    db = openTestDatabase();
    final id = await db.savingsGoalRepository.create(
      SavingsGoalsCompanion.insert(
        name: 'Trip',
        targetPaise: 500000,
        color: '#42A5F5',
        icon: 'flight',
      ),
    );

    await db.savingsGoalRepository.updateGoal(
      id,
      const SavingsGoalsCompanion(targetPaise: Value(600000)),
    );
    expect((await db.savingsGoalRepository.getById(id))!.targetPaise, 600000);

    await db.savingsGoalRepository.deleteGoal(id);
    expect(await db.savingsGoalRepository.getById(id), isNull);
  });

  test(
    'addToSaved adds paise, can go negative to withdraw, and no-ops for a missing id',
    () async {
      db = openTestDatabase();
      final id = await db.savingsGoalRepository.create(
        SavingsGoalsCompanion.insert(
          name: 'Trip',
          targetPaise: 500000,
          color: '#42A5F5',
          icon: 'flight',
        ),
      );

      await db.savingsGoalRepository.addToSaved(id, 20000);
      expect((await db.savingsGoalRepository.getById(id))!.savedPaise, 20000);

      await db.savingsGoalRepository.addToSaved(id, -5000);
      expect((await db.savingsGoalRepository.getById(id))!.savedPaise, 15000);

      final rowsAffected = await db.savingsGoalRepository.addToSaved(
        999999,
        100,
      );
      expect(rowsAffected, 0);
    },
  );

  test(
    'addToSaved clamps at zero when withdrawing more than is saved',
    () async {
      db = openTestDatabase();
      final id = await db.savingsGoalRepository.create(
        SavingsGoalsCompanion.insert(
          name: 'Trip',
          targetPaise: 500000,
          color: '#42A5F5',
          icon: 'flight',
          savedPaise: const Value(15000),
        ),
      );

      await db.savingsGoalRepository.addToSaved(id, -20000);
      expect((await db.savingsGoalRepository.getById(id))!.savedPaise, 0);

      await db.savingsGoalRepository.addToSaved(id, -1);
      expect((await db.savingsGoalRepository.getById(id))!.savedPaise, 0);

      await db.savingsGoalRepository.addToSaved(id, 700);
      expect((await db.savingsGoalRepository.getById(id))!.savedPaise, 700);
    },
  );
}
