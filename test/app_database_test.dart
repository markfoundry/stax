import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  test(
    'eraseAllData clears transactions/budgets/recurring rules, resets categories, keeps accounts',
    () async {
      db = openTestDatabase(seed: true);

      final categoriesBefore = await db.categoryRepository.getAll();
      final foodId = categoriesBefore
          .firstWhere((c) => c.name == 'Food & Dining')
          .id;
      final accountsBefore = await db.accountRepository.getAll();

      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 1000,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          amountPaise: 500000,
          periodStart: DateTime(2026, 7),
        ),
      );
      await db.recurringRuleRepository.create(
        RecurringRulesCompanion.insert(
          amountPaise: 20000,
          type: TransactionType.expense,
          categoryId: foodId,
          frequency: RecurringFrequency.monthly,
          nextRunAt: DateTime(2026, 8, 1),
        ),
      );

      await db.eraseAllData();

      expect(await db.transactionRepository.getAll(), isEmpty);
      expect(await db.budgetRepository.getAll(), isEmpty);
      expect(await db.recurringRuleRepository.getAll(), isEmpty);

      final categoriesAfter = await db.categoryRepository.getAll();
      expect(
        categoriesAfter.map((c) => c.name).toList(),
        categoriesBefore.map((c) => c.name).toList(),
      );
      expect(categoriesAfter.every((c) => !c.archived), isTrue);

      final accountsAfter = await db.accountRepository.getAll();
      expect(
        accountsAfter.map((a) => a.name).toList(),
        accountsBefore.map((a) => a.name).toList(),
      );
    },
  );

  test(
    'eraseAllData is a no-op-safe call on an already-empty database',
    () async {
      db = openTestDatabase(seed: true);

      await db.eraseAllData();

      expect(await db.transactionRepository.getAll(), isEmpty);
      final categoriesAfter = await db.categoryRepository.getAll();
      expect(categoriesAfter, hasLength(9));
      final accountsAfter = await db.accountRepository.getAll();
      expect(accountsAfter, hasLength(4));
    },
  );

  test(
    'a fresh category from eraseAllData can immediately take new transactions',
    () async {
      db = openTestDatabase(seed: true);
      await db.eraseAllData();

      final categories = await db.categoryRepository.getAll();
      final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;

      final txId = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 5000,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 5),
        ),
      );

      expect(await db.transactionRepository.getById(txId), isNotNull);
    },
  );
}
