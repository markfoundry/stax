// CSV amounts are read strictly: a cell is a plain number (with an optional
// sign, currency marker and thousands separators) or the row is skipped and
// reported. Digits are never fished out of something else.

import 'package:csv/csv.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/csv_export_service.dart';
import 'package:stax/services/csv_import_service.dart';
import 'package:stax/services/csv_transaction_codec.dart';

import 'test_utils.dart';

CsvParseResult _parse(String amountCell) => parseTransactionsCsv(
  'date,amount,category\n2026-07-01,"${amountCell.replaceAll('"', '""')}",Food\n',
);

void main() {
  group('refused, with a reason', () {
    const refused = {
      '=1+1': csvAmountFormula, // used to import as 11.00
      '=SUM(A1:A9)': csvAmountFormula,
      '=480': csvAmountFormula,
      '@SUM(1)': csvAmountFormula,
      '+1+1': csvAmountFormula,
      '-2*3': csvAmountFormula,
      "'=1+1": csvAmountFormula,
      '1e5': csvAmountNotNumber, // used to import as 15.00
      '1E5': csvAmountNotNumber,
      '1.5e3': csvAmountNotNumber,
      '0x1F': csvAmountNotNumber,
      'abc': csvAmountNotNumber,
      '12abc': csvAmountNotNumber,
      'N/A': csvAmountNotNumber,
      '50%': csvAmountNotNumber,
      '₹': csvAmountNotNumber,
      '--5': csvAmountNotNumber,
      '0': csvAmountZero,
      '0.00': csvAmountZero,
      '-0': csvAmountZero,
      '₹0': csvAmountZero,
      '(0.00)': csvAmountZero,
      '': csvAmountMissing,
    };
    refused.forEach((cell, reason) {
      test('"$cell" -> $reason', () {
        final parsed = _parse(cell);
        expect(parsed.rows, isEmpty, reason: 'imported "$cell"');
        expect(parsed.issues.single.reason, reason);
        expect(parsed.issues.single.rowNumber, 2);
      });
    });
  });

  group('still accepted', () {
    // cell -> (paise, type with no type column)
    const accepted = {
      '480': (48000, TransactionType.expense),
      '480.00': (48000, TransactionType.expense),
      '480.5': (48050, TransactionType.expense),
      '.5': (50, TransactionType.expense),
      '1,480.50': (148050, TransactionType.expense),
      '1,23,456.50': (12345650, TransactionType.expense), // Indian grouping
      '12,34,567': (123456700, TransactionType.expense),
      '1.234,56': (123456, TransactionType.expense), // European
      '1 234,56': (123456, TransactionType.expense),
      '₹1,480.50': (148050, TransactionType.expense),
      '₹ 480': (48000, TransactionType.expense),
      'Rs. 480': (48000, TransactionType.expense),
      'Rs 1,200': (120000, TransactionType.expense),
      'INR 480.00': (48000, TransactionType.expense),
      '480 INR': (48000, TransactionType.expense),
      '\$12.34': (1234, TransactionType.expense),
      '€9,99': (999, TransactionType.expense),
      '-480.00': (48000, TransactionType.expense),
      '−480.00': (48000, TransactionType.expense), // U+2212
      '-₹480': (48000, TransactionType.expense),
      '₹-480': (48000, TransactionType.expense),
      '+480.00': (48000, TransactionType.income),
      '(480.00)': (48000, TransactionType.expense), // accounting negative
      '(₹1,480.50)': (148050, TransactionType.expense),
    };
    accepted.forEach((cell, expected) {
      test('"$cell" -> ${expected.$1} paise', () {
        final parsed = _parse(cell);
        expect(parsed.issues, isEmpty, reason: 'refused "$cell"');
        expect(parsed.rows.single.row.amountPaise, expected.$1);
        expect(parsed.rows.single.row.type, expected.$2);
      });
    });
  });

  group('the import report', () {
    late AppDatabase db;
    setUp(() => db = openTestDatabase(seed: true));
    tearDown(() => db.close());

    Future<CsvImportSummary> import(String csv) =>
        const CsvImportService().importCsv(
          csvContent: csv,
          transactionRepository: db.transactionRepository,
          categoryRepository: db.categoryRepository,
          accountRepository: db.accountRepository,
          database: db,
        );

    test('says how many rows were skipped and why, by row number', () async {
      final summary = await import(
        'date,amount,category\n'
        '2026-07-01,480.00,Food & Dining\n' // row 2: ok
        '2026-07-02,=1+1,Food & Dining\n' // row 3
        '2026-07-03,1e5,Food & Dining\n' // row 4
        '2026-07-04,0,Food & Dining\n' // row 5
        '2026-07-05,0.00,Food & Dining\n' // row 6
        'not-a-date,10,Food & Dining\n' // row 7
        '2026-07-01,480.00,Food & Dining\n', // row 8: duplicate of row 2
      );

      expect(summary.importedCount, 1);
      expect(summary.totalSkipped, 6);
      expect(summary.skippedByReason, {
        csvAmountFormula: [3],
        csvAmountNotNumber: [4],
        csvAmountZero: [5, 6],
        'missing or invalid date': [7],
      });
      expect(summary.describe().split('\n'), [
        'Imported 1 transaction.',
        'Skipped 6 rows:',
        '- 1 row: already in Stax',
        '- 1 row: amount is a formula, not a number (row 3)',
        '- 1 row: amount is not a plain number (row 4)',
        '- 2 rows: amount is zero (rows 5, 6)',
        '- 1 row: missing or invalid date (row 7)',
      ]);

      // Nothing wrong was saved: one row, the right amount.
      final saved = await db.transactionRepository.getAll();
      expect(saved.single.amountPaise, 48000);
    });

    test('a clean import reports no skips', () async {
      final summary = await import(
        'date,amount,category\n2026-07-01,480.00,Food & Dining\n',
      );
      expect(summary.totalSkipped, 0);
      expect(summary.describe(), 'Imported 1 transaction.');
    });

    test(
      'a long list of one reason names the first rows and counts the rest',
      () async {
        final rows = [
          for (var day = 1; day <= 8; day++) '2026-07-0$day,0,Food & Dining',
        ].join('\n');
        final summary = await import('date,amount,category\n$rows\n');
        expect(summary.describe().split('\n'), [
          'Imported 0 transactions.',
          'Skipped 8 rows:',
          '- 8 rows: amount is zero (rows 2, 3, 4, 5, 6 and 3 more)',
        ]);
      },
    );
  });

  group('export neutralises formula-looking text', () {
    const triggers = ['=', '+', '-', '@'];

    for (final trigger in triggers) {
      test('a cell starting with "$trigger" is written as text', () {
        final value = '${trigger}cmd|calc';
        final csv = encodeTransactionsCsv([
          CsvTransactionRow(
            occurredAt: DateTime(2026, 7, 1),
            type: TransactionType.expense,
            amountPaise: 10000,
            categoryName: value,
            accountName: value,
            payee: value,
            note: value,
          ),
        ]);
        final cells = Csv().decode(csv.substring(1)).last;
        // category, account, payee, note
        for (final index in [3, 4, 5, 6]) {
          expect(cells[index], "'$value", reason: 'column $index');
        }
        // No cell of the data row starts with a trigger character.
        for (final cell in cells) {
          expect(triggers.contains('$cell'.substring(0, 1)), isFalse);
        }
        // And it reads back as what the user typed.
        final back = parseTransactionsCsv(csv).rows.single.row;
        expect(back.payee, value);
        expect(back.note, value);
        expect(back.categoryName, value);
      });
    }

    test('the whole export path: a hostile payee from the database', () async {
      final db = openTestDatabase(seed: true);
      addTearDown(db.close);
      final cat = (await db.categoryRepository.getAll()).first.id;
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 19950,
          type: TransactionType.expense,
          categoryId: cat,
          occurredAt: DateTime(2026, 7, 1),
          payee: const Value('=HYPERLINK("http://x","y")'),
          note: const Value('@SUM(1+1)'),
        ),
      );
      final csv = await const CsvExportService().buildCsv(
        transactionRepository: db.transactionRepository,
        categoryRepository: db.categoryRepository,
        accountRepository: db.accountRepository,
      );
      final cells = Csv().decode(csv.substring(1)).last;
      expect(cells[2].toString(), '199.50');
      expect(cells[5], '\'=HYPERLINK("http://x","y")');
      expect(cells[6], "'@SUM(1+1)");
    });
  });
}
