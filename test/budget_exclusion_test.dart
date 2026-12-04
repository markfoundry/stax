import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

/// An expense the user keeps out of the budget leaves every budget figure
/// (Budgets, alerts, Home's left/ring, the widget all read these), but is
/// still money spent.
void main() {
  late AppDatabase db;
  late int foodId;

  setUp(() async {
    db = openTestDatabase();
    foodId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Food',
        color: '#FF7043',
        icon: 'restaurant',
        kind: CategoryKind.expense,
      ),
    );
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: const Value(null),
        amountPaise: 100000,
        periodStart: DateTime(2026, 12),
      ),
    );
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: Value(foodId),
        amountPaise: 40000,
        periodStart: DateTime(2026, 12),
      ),
    );
  });

  tearDown(() => db.close());

  Future<void> spend(
    int paise, {
    bool outside = false,
    TransactionType type = TransactionType.expense,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: type,
      categoryId: foodId,
      occurredAt: DateTime(2026, 12, 10, 12),
      excludeFromBudget: Value(outside),
    ),
  );

  group('budget spend', () {
    test(
      'an entry kept outside the budget leaves overall and category',
      () async {
        await spend(10000);
        await spend(25000, outside: true);

        final budgets = await db.budgetRepository.budgetVsSpentForMonth(
          2026,
          12,
        );
        final overall = budgets.firstWhere((b) => b.categoryId == null);
        final food = budgets.firstWhere((b) => b.categoryId == foodId);

        expect(overall.spentPaise, 10000);
        expect(food.spentPaise, 10000);
      },
    );

    test('it still counts as money spent', () async {
      await spend(10000);
      await spend(25000, outside: true);

      expect(
        await db.transactionRepository.totalSpentForMonth(2026, 12),
        35000,
      );
    });

    test('with nothing kept outside, nothing changes', () async {
      await spend(10000);
      await spend(25000);

      final budgets = await db.budgetRepository.budgetVsSpentForMonth(2026, 12);

      expect(budgets.firstWhere((b) => b.categoryId == null).spentPaise, 35000);
    });

    test('a flagged entry cannot push a budget over the alert line', () async {
      // 40k category budget: 30k counted is 75%; the 20k one-off would make
      // it 125% if it counted.
      await spend(30000);
      await spend(20000, outside: true);

      final food = (await db.budgetRepository.budgetVsSpentForMonth(
        2026,
        12,
      )).firstWhere((b) => b.categoryId == foodId);

      expect(food.spentPaise / food.budgetedPaise, closeTo(0.75, 0.001));
    });
  });

  test('every existing entry counts after the v7 upgrade', () async {
    // A database at schema v6: a transactions table without the column.
    final upgraded = AppDatabase(
      executor: NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE transactions (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              amount_paise INTEGER NOT NULL,
              type INTEGER NOT NULL,
              category_id INTEGER NOT NULL,
              account_id INTEGER,
              payee TEXT,
              note TEXT,
              occurred_at INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              source INTEGER NOT NULL DEFAULT 0,
              receipt_path TEXT,
              recurring_rule_id INTEGER
            )
          ''');
          raw.execute(
            'INSERT INTO transactions (amount_paise, type, category_id, '
            'occurred_at, created_at, updated_at) '
            'VALUES (5000, 0, 1, 1790000000, 1790000000, 1790000000)',
          );
          raw.execute('PRAGMA user_version = 6');
        },
      ),
      seedOnCreate: false,
    );
    addTearDown(upgraded.close);

    final rows = await upgraded.select(upgraded.transactions).get();

    expect(rows, hasLength(1));
    expect(rows.single.amountPaise, 5000);
    expect(rows.single.excludeFromBudget, isFalse);
  });
}
