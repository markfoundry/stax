import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup_service.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  test('buildBackup includes every table with the right counts', () async {
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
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

    final backup = await const BackupService().buildBackup(
      transactionRepository: db.transactionRepository,
      categoryRepository: db.categoryRepository,
      accountRepository: db.accountRepository,
      budgetRepository: db.budgetRepository,
      recurringRuleRepository: db.recurringRuleRepository,
    );

    expect(backup['app'], 'stax');
    expect(backup['categories'], hasLength(categories.length));
    expect(backup['accounts'], hasLength(4)); // Cash, UPI, Card, Bank
    expect(backup['transactions'], hasLength(1));
    expect(backup['budgets'], hasLength(1));
    expect(backup['recurringRules'], isEmpty);
  });

  test('buildBackupJson produces valid, parseable JSON', () async {
    final json = await const BackupService().buildBackupJson(
      transactionRepository: db.transactionRepository,
      categoryRepository: db.categoryRepository,
      accountRepository: db.accountRepository,
      budgetRepository: db.budgetRepository,
      recurringRuleRepository: db.recurringRuleRepository,
    );

    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded['version'], 1);
    expect(decoded['categories'], isA<List>());
  });
}
