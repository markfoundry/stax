import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/csv_export_service.dart';
import 'package:stax/services/csv_transaction_codec.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  test('buildCsv with no transactions is just the header row', () async {
    final csv = await const CsvExportService().buildCsv(
      transactionRepository: db.transactionRepository,
      categoryRepository: db.categoryRepository,
      accountRepository: db.accountRepository,
    );

    final parsed = parseTransactionsCsv(csv);
    expect(parsed.rows, isEmpty);
    expect(parsed.issues, isEmpty);
    expect(csv, contains('date'));
    expect(csv, contains('amount'));
  });

  test(
    'buildCsv joins in category/account names and round-trips through parseTransactionsCsv',
    () async {
      final categories = await db.categoryRepository.getAll();
      final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
      final incomeId = categories.firstWhere((c) => c.name == 'Income').id;
      final accounts = await db.accountRepository.getAll();
      final upiId = accounts.firstWhere((a) => a.name == 'UPI').id;

      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 48000,
          type: TransactionType.expense,
          categoryId: foodId,
          accountId: Value(upiId),
          payee: const Value('Swiggy'),
          note: const Value('late dinner'),
          occurredAt: DateTime(2026, 7, 1, 19, 40),
        ),
      );
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 6500000,
          type: TransactionType.income,
          categoryId: incomeId,
          occurredAt: DateTime(2026, 7, 1, 9),
        ),
      );

      final csv = await const CsvExportService().buildCsv(
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
      );
      final parsed = parseTransactionsCsv(csv);

      expect(parsed.issues, isEmpty);
      expect(parsed.rows, hasLength(2));

      final expense = parsed.rows
          .map((r) => r.row)
          .firstWhere((r) => r.type == TransactionType.expense);
      expect(expense.categoryName, 'Food & Dining');
      expect(expense.accountName, 'UPI');
      expect(expense.payee, 'Swiggy');
      expect(expense.note, 'late dinner');
      expect(expense.amountPaise, 48000);

      final income = parsed.rows
          .map((r) => r.row)
          .firstWhere((r) => r.type == TransactionType.income);
      expect(income.categoryName, 'Income');
      expect(
        income.accountName,
        isNull,
      ); // no account was set on this transaction
      expect(income.amountPaise, 6500000);
    },
  );
}
