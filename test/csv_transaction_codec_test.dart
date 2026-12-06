import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/csv_transaction_codec.dart';

void main() {
  group('encode + parse round-trip', () {
    test('preserves every field for a full row', () {
      final rows = [
        CsvTransactionRow(
          occurredAt: DateTime(2026, 7, 1, 19, 40),
          type: TransactionType.expense,
          amountPaise: 48000,
          categoryName: 'Food & Dining',
          accountName: 'UPI',
          payee: 'Swiggy',
          note: 'late dinner',
        ),
        CsvTransactionRow(
          occurredAt: DateTime(2026, 7, 1, 9),
          type: TransactionType.income,
          amountPaise: 6500000,
          categoryName: 'Income',
          accountName: 'Bank',
          payee: 'Salary',
          note: null,
        ),
      ];

      final parsed = parseTransactionsCsv(encodeTransactionsCsv(rows));

      expect(parsed.issues, isEmpty);
      expect(parsed.rows, hasLength(2));
      final first = parsed.rows[0].row;
      expect(first.occurredAt, rows[0].occurredAt);
      expect(first.type, TransactionType.expense);
      expect(first.amountPaise, 48000);
      expect(first.categoryName, 'Food & Dining');
      expect(first.accountName, 'UPI');
      expect(first.payee, 'Swiggy');
      expect(first.note, 'late dinner');
      final second = parsed.rows[1].row;
      expect(second.type, TransactionType.income);
      expect(second.note, isNull);
    });

    test(
      'round-trips null account/payee/note back to null, not empty string',
      () {
        final row = CsvTransactionRow(
          occurredAt: DateTime(2026, 1, 5),
          type: TransactionType.expense,
          amountPaise: 1000,
          categoryName: 'Other',
        );

        final parsed = parseTransactionsCsv(encodeTransactionsCsv([row]));

        final result = parsed.rows.single.row;
        expect(result.accountName, isNull);
        expect(result.payee, isNull);
        expect(result.note, isNull);
      },
    );

    test('a category name containing a comma survives quoting', () {
      final row = CsvTransactionRow(
        occurredAt: DateTime(2026, 1, 5),
        type: TransactionType.expense,
        amountPaise: 500,
        categoryName: 'Gifts, Misc',
        note: 'has a "quote" too',
      );

      final parsed = parseTransactionsCsv(encodeTransactionsCsv([row]));

      final result = parsed.rows.single.row;
      expect(result.categoryName, 'Gifts, Misc');
      expect(result.note, 'has a "quote" too');
    });

    test(
      'empty row list encodes to just the header and parses back to nothing',
      () {
        final csv = encodeTransactionsCsv([]);
        final parsed = parseTransactionsCsv(csv);

        expect(parsed.rows, isEmpty);
        expect(parsed.issues, isEmpty);
      },
    );
  });

  group('parseTransactionsCsv tolerance', () {
    test('matches flexible/differently-cased headers in a different order', () {
      const csv =
          'Merchant,Notes,Amount,Category Name,Txn Date\n'
          'Swiggy,late dinner,480.00,Food,2026-07-01\n';

      final parsed = parseTransactionsCsv(csv);

      expect(parsed.issues, isEmpty);
      final row = parsed.rows.single.row;
      expect(row.payee, 'Swiggy');
      expect(row.note, 'late dinner');
      expect(row.amountPaise, 48000);
      expect(row.categoryName, 'Food');
      expect(row.occurredAt, DateTime(2026, 7, 1));
    });

    test(
      'infers expense from a negative amount when there is no type column',
      () {
        const csv = 'date,amount,category\n2026-07-01,-480.00,Food\n';

        final row = parseTransactionsCsv(csv).rows.single.row;

        expect(row.type, TransactionType.expense);
        expect(row.amountPaise, 48000);
      },
    );

    test(
      'infers income from an explicitly positive amount when there is no type column',
      () {
        const csv = 'date,amount,category\n2026-07-01,+480.00,Salary\n';

        final row = parseTransactionsCsv(csv).rows.single.row;

        expect(row.type, TransactionType.income);
      },
    );

    test(
      'defaults to expense for a bare unsigned amount with no type column',
      () {
        const csv = 'date,amount,category\n2026-07-01,480.00,Food\n';

        final row = parseTransactionsCsv(csv).rows.single.row;

        expect(row.type, TransactionType.expense);
      },
    );

    test('an explicit type column wins over the amount sign', () {
      const csv =
          'date,amount,type,category\n2026-07-01,-480.00,income,Refund\n';

      final row = parseTransactionsCsv(csv).rows.single.row;

      expect(row.type, TransactionType.income);
    });

    test('strips currency symbols and thousand separators from amount', () {
      const csv = 'date,amount,category\n2026-07-01,"₹1,480.50",Shopping\n';

      final row = parseTransactionsCsv(csv).rows.single.row;

      expect(row.amountPaise, 148050);
    });

    test('accounting-style parens mean negative (expense)', () {
      const csv = 'date,amount,category\n2026-07-01,(480.00),Food\n';

      final row = parseTransactionsCsv(csv).rows.single.row;

      expect(row.type, TransactionType.expense);
      expect(row.amountPaise, 48000);
    });

    test('missing category defaults to Other', () {
      const csv = 'date,amount\n2026-07-01,100\n';

      final row = parseTransactionsCsv(csv).rows.single.row;

      expect(row.categoryName, 'Other');
    });

    for (final case_ in [
      (
        '15/01/2024',
        DateTime(2024, 1, 15),
      ), // day-first, unambiguous (day > 12)
      (
        '01/25/2024',
        DateTime(2024, 1, 25),
      ), // month-first, unambiguous (middle > 12)
      ('2024-01-15', DateTime(2024, 1, 15)), // iso
      ('2024/01/15', DateTime(2024, 1, 15)), // iso with slashes
      ('15-Jan-2024', DateTime(2024, 1, 15)), // day-month name-year
      ('Jan 15, 2024', DateTime(2024, 1, 15)), // month name-day-year
      ('15 Jan 2024', DateTime(2024, 1, 15)),
    ]) {
      test('parses date format "${case_.$1}"', () {
        // Quoted since "Jan 15, 2024" contains a comma of its own.
        final csv = 'date,amount,category\n"${case_.$1}",100,Food\n';
        final row = parseTransactionsCsv(csv).rows.single.row;
        expect(row.occurredAt, case_.$2);
      });
    }
  });

  group('malformed input handling', () {
    test('empty content parses to nothing without throwing', () {
      final parsed = parseTransactionsCsv('');
      expect(parsed.rows, isEmpty);
      expect(parsed.issues, isEmpty);
    });

    test(
      'a row with no amount at all is skipped with a reason, not thrown',
      () {
        const csv = 'date,amount,category\n2026-07-01,,Food\n';

        final parsed = parseTransactionsCsv(csv);

        expect(parsed.rows, isEmpty);
        expect(parsed.issues.single.reason, contains('amount'));
        expect(parsed.issues.single.rowNumber, 2);
      },
    );

    test('a row with an unparseable date is skipped with a reason', () {
      const csv = 'date,amount,category\nnot-a-date,100,Food\n';

      final parsed = parseTransactionsCsv(csv);

      expect(parsed.rows, isEmpty);
      expect(parsed.issues.single.reason, contains('date'));
    });

    test('a ragged row shorter than the header is skipped, not a crash', () {
      const csv = 'date,amount,category,note\n2026-07-01\n';

      final parsed = parseTransactionsCsv(csv);

      expect(parsed.rows, isEmpty);
      expect(parsed.issues, hasLength(1));
    });

    test('a blank line is skipped silently, without an issue', () {
      const csv = 'date,amount,category\n2026-07-01,100,Food\n\n,,,\n';

      final parsed = parseTransactionsCsv(csv);

      expect(parsed.rows, hasLength(1));
      expect(parsed.issues, isEmpty);
    });

    test(
      'valid rows still import when other rows in the same file are malformed',
      () {
        const csv =
            'date,amount,category\n'
            '2026-07-01,100,Food\n'
            'garbage,garbage,Food\n'
            '2026-07-02,200,Transport\n';

        final parsed = parseTransactionsCsv(csv);

        expect(parsed.rows, hasLength(2));
        expect(parsed.issues, hasLength(1));
      },
    );

    test(
      'a completely unrelated csv fails every row gracefully instead of crashing',
      () {
        const csv = 'foo,bar,baz\n1,2,3\n4,5,6\n';

        final parsed = parseTransactionsCsv(csv);

        expect(parsed.rows, isEmpty);
        expect(parsed.issues, hasLength(2));
      },
    );
  });

  group('spreadsheet safety', () {
    test('escapes cells that would execute as formulas in Excel/Sheets', () {
      final csv = encodeTransactionsCsv([
        CsvTransactionRow(
          occurredAt: DateTime(2026, 7, 1),
          type: TransactionType.expense,
          amountPaise: 10000,
          categoryName: 'Food',
          payee: '=HYPERLINK("http://evil","x")',
          note: '+1234',
        ),
      ]);

      expect(csv, contains('\'=HYPERLINK'));
      expect(csv, contains('\'+1234'));
    });

    test('escaping round-trips back to the original text', () {
      final original = CsvTransactionRow(
        occurredAt: DateTime(2026, 7, 1),
        type: TransactionType.expense,
        amountPaise: 10000,
        categoryName: 'Food',
        payee: '=SUM(A1:A2)',
        note: '@handle',
      );

      final parsed = parseTransactionsCsv(encodeTransactionsCsv([original]));

      expect(parsed.issues, isEmpty);
      expect(parsed.rows.single.row.payee, '=SUM(A1:A2)');
      expect(parsed.rows.single.row.note, '@handle');
    });

    test('a payee that genuinely starts with an apostrophe is preserved', () {
      final original = CsvTransactionRow(
        occurredAt: DateTime(2026, 7, 1),
        type: TransactionType.expense,
        amountPaise: 10000,
        categoryName: 'Food',
        payee: "'Tis the season",
      );

      final parsed = parseTransactionsCsv(encodeTransactionsCsv([original]));

      expect(parsed.rows.single.row.payee, "'Tis the season");
    });

    test('exports lead with a UTF-8 BOM and re-import cleanly', () {
      final csv = encodeTransactionsCsv([
        CsvTransactionRow(
          occurredAt: DateTime(2026, 7, 1),
          type: TransactionType.expense,
          amountPaise: 10000,
          categoryName: 'Food',
          payee: 'Café naïve 🍜',
        ),
      ]);

      expect(
        csv.codeUnitAt(0),
        0xFEFF,
        reason: 'Excel needs the BOM to read UTF-8',
      );
      final parsed = parseTransactionsCsv(csv);
      expect(parsed.issues, isEmpty);
      expect(parsed.rows.single.row.payee, 'Café naïve 🍜');
    });

    test('European-formatted amounts import at the right magnitude', () {
      final parsed = parseTransactionsCsv(
        'date,amount,category\n2026-07-01,"1.234,56",Food\n',
      );

      expect(parsed.rows.single.row.amountPaise, 123456);
    });
  });
}
