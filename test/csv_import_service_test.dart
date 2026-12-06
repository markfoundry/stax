import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/csv_export_service.dart';
import 'package:stax/services/csv_import_service.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  test(
    'maps to an existing category case-insensitively, without creating a duplicate',
    () async {
      const csv = 'date,amount,category\n2026-07-01,100,food & dining\n';
      final categoriesBefore = await db.categoryRepository.getAll();
      final foodId = categoriesBefore
          .firstWhere((c) => c.name == 'Food & Dining')
          .id;

      final summary = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );

      expect(summary.importedCount, 1);
      expect(summary.categoriesCreated, 0);
      expect(
        await db.categoryRepository.getAll(),
        hasLength(categoriesBefore.length),
      );
      final saved = (await db.transactionRepository.getAll()).single;
      expect(saved.categoryId, foodId);
    },
  );

  test(
    'auto-creates a missing category with a sensible default color/icon and matching kind',
    () async {
      const csv = 'date,amount,category\n2026-07-01,499,Subscriptions\n';

      final summary = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );

      expect(summary.categoriesCreated, 1);
      final created = (await db.categoryRepository.getAll()).firstWhere(
        (c) => c.name == 'Subscriptions',
      );
      expect(created.color, '#78909C');
      expect(created.icon, 'category');
      expect(created.kind, CategoryKind.expense);
    },
  );

  test(
    'reuses the same newly-created category across multiple rows instead of duplicating it',
    () async {
      const csv =
          'date,amount,category\n2026-07-01,100,Pets\n2026-07-02,200,Pets\n';

      final summary = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );

      expect(summary.importedCount, 2);
      expect(summary.categoriesCreated, 1);
      final saved = await db.transactionRepository.getAll();
      expect(saved.map((t) => t.categoryId).toSet(), hasLength(1));
    },
  );

  test('matches an existing account case-insensitively', () async {
    const csv = 'date,amount,category,account\n2026-07-01,100,Food,upi\n';
    final upiId = (await db.accountRepository.getAll())
        .firstWhere((a) => a.name == 'UPI')
        .id;

    await const CsvImportService().importCsv(
      csvContent: csv,
      transactionRepository: db.transactionRepository,
      categoryRepository: db.categoryRepository,
      accountRepository: db.accountRepository,
      database: db,
    );

    final saved = (await db.transactionRepository.getAll()).single;
    expect(saved.accountId, upiId);
  });

  test(
    'leaves accountId null (and creates no account) when the name matches nothing',
    () async {
      const csv =
          'date,amount,category,account\n2026-07-01,100,Food,Some Foreign Wallet\n';
      final accountsBefore = await db.accountRepository.getAll();

      await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );

      final saved = (await db.transactionRepository.getAll()).single;
      expect(saved.accountId, isNull);
      expect(
        await db.accountRepository.getAll(),
        hasLength(accountsBefore.length),
      );
    },
  );

  test(
    'skips malformed rows but still imports the valid ones, reporting why',
    () async {
      const csv =
          'date,amount,category\n'
          '2026-07-01,100,Food\n'
          'not-a-date,200,Food\n';

      final summary = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );

      expect(summary.importedCount, 1);
      expect(summary.skipped, hasLength(1));
      expect(summary.skipped.single.rowNumber, 3);
      expect(summary.skipped.single.reason, contains('date'));
      expect(await db.transactionRepository.getAll(), hasLength(1));
    },
  );

  test(
    'a full export from one database imports losslessly into another',
    () async {
      final categories = await db.categoryRepository.getAll();
      final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
      final incomeId = categories.firstWhere((c) => c.name == 'Income').id;
      final upiId = (await db.accountRepository.getAll())
          .firstWhere((a) => a.name == 'UPI')
          .id;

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

      final freshDb = openTestDatabase(seed: true);
      addTearDown(freshDb.close);

      final summary = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: freshDb.transactionRepository,
        categoryRepository: freshDb.categoryRepository,
        accountRepository: freshDb.accountRepository,
        database: freshDb,
      );

      expect(summary.importedCount, 2);
      expect(summary.skipped, isEmpty);
      expect(
        summary.categoriesCreated,
        0,
      ); // Food & Dining / Income already exist from the seed

      final imported = await freshDb.transactionRepository.getAll();
      final freshCategories = await freshDb.categoryRepository.getAll();
      final freshFoodId = freshCategories
          .firstWhere((c) => c.name == 'Food & Dining')
          .id;
      final freshUpiId = (await freshDb.accountRepository.getAll())
          .firstWhere((a) => a.name == 'UPI')
          .id;

      final expense = imported.firstWhere(
        (t) => t.type == TransactionType.expense,
      );
      expect(expense.amountPaise, 48000);
      expect(expense.categoryId, freshFoodId);
      expect(expense.accountId, freshUpiId);
      expect(expense.payee, 'Swiggy');
      expect(expense.note, 'late dinner');
      expect(expense.occurredAt, DateTime(2026, 7, 1, 19, 40));

      final income = imported.firstWhere(
        (t) => t.type == TransactionType.income,
      );
      expect(income.amountPaise, 6500000);
    },
  );

  test(
    're-importing the same file skips duplicates instead of doubling',
    () async {
      const csv =
          'date,amount,category,payee\n'
          '2026-07-01,100,food & dining,Cafe\n'
          '2026-07-02,250,food & dining,Deli\n';

      final first = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );
      final second = await const CsvImportService().importCsv(
        csvContent: csv,
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
        database: db,
      );

      expect(first.importedCount, 2);
      expect(second.importedCount, 0);
      expect(second.duplicatesSkipped, 2);
      expect(
        await db.transactionRepository.getAll(),
        hasLength(2),
        reason: 'the second import must not double the ledger',
      );
    },
  );

  test('a genuinely new row still imports alongside duplicates', () async {
    const first =
        'date,amount,category,payee\n2026-07-01,100,food & dining,Cafe\n';
    const second =
        'date,amount,category,payee\n'
        '2026-07-01,100,food & dining,Cafe\n'
        '2026-07-03,400,food & dining,Diner\n';

    await const CsvImportService().importCsv(
      csvContent: first,
      transactionRepository: db.transactionRepository,
      categoryRepository: db.categoryRepository,
      accountRepository: db.accountRepository,
      database: db,
    );
    final summary = await const CsvImportService().importCsv(
      csvContent: second,
      transactionRepository: db.transactionRepository,
      categoryRepository: db.categoryRepository,
      accountRepository: db.accountRepository,
      database: db,
    );

    expect(summary.importedCount, 1);
    expect(summary.duplicatesSkipped, 1);
    expect(await db.transactionRepository.getAll(), hasLength(2));
  });
}
