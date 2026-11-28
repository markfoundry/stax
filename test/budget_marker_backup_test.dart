import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/services/backup/backup_format.dart';
import 'package:stax/services/backup/backup_restore_service.dart';
import 'package:stax/services/backup_service.dart';

import 'backup_test_utils.dart';
import 'test_utils.dart';

// A zero-amount budget row means "ended from this month on" (see
// BudgetRepository.removeForMonth). Any restore must keep it, or a removed
// budget comes back from the earlier month it carried from.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = openTestDatabase(seed: true);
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
  });
  tearDown(() => db.close());

  test(
    'the backup keeps the end-of-budget marker next to the budget it ends',
    () async {
      final data =
          (await const BackupService().buildBackup(database: db))['data']
              as Map<String, dynamic>;

      final budgets = (data['budgets'] as List).cast<Map<String, dynamic>>();
      expect(budgets.map((b) => b['amountPaise']).toSet(), {3000000, 0});
      expect(
        budgets
            .map((b) => DateTime.parse(b['periodStart'] as String).toLocal())
            .toSet(),
        {DateTime(2026, 9), DateTime(2026, 11)},
      );
    },
  );

  test('a restore brings the marker back, so the budget stays ended', () async {
    final bytes = await backupBytes(db);
    final fresh = openTestDatabase(seed: true);
    addTearDown(fresh.close);

    await const BackupRestoreService().restore(
      database: fresh,
      backup: BackupData.parse(bytes),
    );

    final rows = await fresh.select(fresh.budgets).get();
    expect(rows.map((b) => b.amountPaise).toSet(), {3000000, 0});
  });
}
