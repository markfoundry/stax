// CSV amounts are read strictly: a cell is a plain number (with an optional
// sign, currency marker and thousands separators) or the row is skipped and
// reported. Digits are never fished out of something else.

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/csv_import_service.dart';
import 'package:stax/services/csv_transaction_codec.dart';

import 'test_utils.dart';

CsvParseResult _parse(String amountCell) => parseTransactionsCsv(
  'date,amount,category\n2026-07-01,"${amountCell.replaceAll('"', '""')}",Food\n',
);

void main() {
  test('cells that are not a plain number are refused, with the reason', () {
    const refused = {
      '=1+1': csvAmountFormula, // used to import as 11.00
      '@SUM(1)': csvAmountFormula,
      '+1+1': csvAmountFormula,
      "'=1+1": csvAmountFormula,
      '1e5': csvAmountNotNumber, // used to import as 15.00
      '0x1F': csvAmountNotNumber,
      '12abc': csvAmountNotNumber,
      '50%': csvAmountNotNumber,
      '₹': csvAmountNotNumber,
      '--5': csvAmountNotNumber,
      '0': csvAmountZero,
      '(0.00)': csvAmountZero,
      '': csvAmountMissing,
    };
    refused.forEach((cell, reason) {
      final parsed = _parse(cell);
      expect(parsed.rows, isEmpty, reason: 'imported "$cell"');
      expect(parsed.issues.single.reason, reason, reason: '"$cell"');
      expect(parsed.issues.single.rowNumber, 2);
    });
  });

  test('every format that imported before still does', () {
    const expense = TransactionType.expense;
    // cell -> (paise, type when there is no type column)
    const accepted = {
      '480': (48000, expense),
      '480.5': (48050, expense),
      '.5': (50, expense),
      '1,480.50': (148050, expense),
      '1,23,456.50': (12345650, expense), // Indian grouping
      '1.234,56': (123456, expense), // European
      // Thousands separators: space, no-break space, thin space, narrow
      // no-break space (French and Swiss exports), apostrophe (Swiss).
      '1 234,56': (123456, expense),
      '1 234,56': (123456, expense),
      '1 234,56': (123456, expense),
      '1 234,56': (123456, expense),
      '12 345 678': (1234567800, expense),
      "1'234.56": (123456, expense),
      '1 234,56 €': (123456, expense),
      '₹1,480.50': (148050, expense),
      'Rs. 480': (48000, expense),
      '480 INR': (48000, expense),
      '\$12.34': (1234, expense),
      '-480.00': (48000, expense),
      '−480.00': (48000, expense), // U+2212
      '₹-480': (48000, expense),
      '+480.00': (48000, TransactionType.income),
      '(480.00)': (48000, expense), // accounting negative
      '₹(480.00)': (48000, expense),
    };
    accepted.forEach((cell, expected) {
      final parsed = _parse(cell);
      expect(parsed.issues, isEmpty, reason: 'refused "$cell"');
      final row = parsed.rows.single.row;
      expect((row.amountPaise, row.type), expected, reason: '"$cell"');
    });
  });

  test('the import report says how many rows were skipped and why', () async {
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    Future<CsvImportSummary> import(String rows) =>
        const CsvImportService().importCsv(
          csvContent: 'date,amount,category\n$rows',
          transactionRepository: db.transactionRepository,
          categoryRepository: db.categoryRepository,
          accountRepository: db.accountRepository,
          database: db,
        );

    final summary = await import(
      '2026-07-01,480.00,Food & Dining\n' // row 2: imported
      '2026-07-02,=1+1,Food & Dining\n'
      '2026-07-03,1e5,Food & Dining\n'
      '2026-07-04,0,Food & Dining\n'
      '2026-07-05,0.00,Food & Dining\n'
      'not-a-date,10,Food & Dining\n'
      '2026-07-01,480.00,Food & Dining\n', // row 8: duplicate of row 2
    );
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
    expect((await db.transactionRepository.getAll()).single.amountPaise, 48000);

    // Many rows with one reason: the first few are named, the rest counted.
    final zeros = [for (var d = 1; d <= 8; d++) '2026-08-0$d,0,Food & Dining'];
    expect((await import('${zeros.join('\n')}\n')).describe().split('\n'), [
      'Imported 0 transactions.',
      'Skipped 8 rows:',
      '- 8 rows: amount is zero (rows 2, 3, 4, 5, 6 and 3 more)',
    ]);
  });

  test('export writes formula-looking text as text, in every free column', () {
    for (final trigger in ['=', '+', '-', '@']) {
      final value = '${trigger}cmd|calc';
      final csv = encodeTransactionsCsv([
        CsvTransactionRow(
          occurredAt: DateTime(2026, 7, 1),
          type: TransactionType.expense,
          amountPaise: 19950,
          categoryName: value,
          accountName: value,
          payee: value,
          note: value,
        ),
      ]);
      final cells = Csv().decode(csv.substring(1)).last;
      expect(cells[2].toString(), '199.50');
      // category, account, payee, note
      expect(cells.sublist(3, 7), List.filled(4, "'$value"));
      // And it reads back as what the user typed.
      final back = parseTransactionsCsv(csv).rows.single.row;
      expect((back.categoryName, back.payee, back.note), (value, value, value));
    }
  });
}
