import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/services/backup_service.dart';

import 'test_utils.dart';

// A zero-amount budget row means "ended from this month on" (see
// BudgetRepository.removeForMonth). Any restore must keep it, or a removed
// budget comes back from the earlier month it carried from.
void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  test(
    'the backup keeps the end-of-budget marker next to the budget it ends',
    () async {
      await db.budgetRepository.setForMonth(
        categoryId: null,
        year: 2026,
        month: 9,
        amountPaise: 3000000,
      );
      await db.budgetRepository.removeForMonth(
        categoryId: null,
        year: 2026,
        month: 11,
      );

      final backup = await const BackupService().buildBackup(
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        budgetRepository: db.budgetRepository,
        recurringRuleRepository: db.recurringRuleRepository,
      );

      final budgets = (backup['budgets'] as List).cast<Map<String, dynamic>>();
      expect(budgets.map((b) => b['amountPaise']).toSet(), {3000000, 0});
      expect(
        budgets.map((b) => DateTime.parse(b['periodStart'] as String)).toSet(),
        {DateTime(2026, 9), DateTime(2026, 11)},
      );
    },
  );
}
