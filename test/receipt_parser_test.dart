// Pure Dart-level checks for the OCR/share-text heuristics - parseReceipt
// and resolveCategoryId are plain functions over strings/a category list,
// no widget pumping or DB needed (see category_visuals_test.dart for the
// same style).

import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/receipt_scan/receipt_draft_builder.dart';
import 'package:stax/services/receipt_scan/receipt_parser.dart';

Category _category(int id, String name) => Category(
  id: id,
  name: name,
  color: '#000000',
  icon: 'category',
  kind: CategoryKind.expense,
  sortOrder: 0,
  archived: false,
);

void main() {
  group('parseReceipt: amount', () {
    test('extracts a leading-currency amount from shared UPI text', () {
      final parsed = parseReceipt(
        '₹250 paid to Swiggy\n09 Jul 2026, 8:40 pm',
        source: TransactionSource.share,
      );
      expect(parsed.amountPaise, 25000);
      expect(parsed.currencyCode, 'INR');
    });

    test(
      'prefers a Total line over Subtotal/Delivery Fee on an OCR receipt',
      () {
        final parsed = parseReceipt('''
Swiggy
Subtotal ₹430.00
Delivery Fee ₹20.00
Total ₹480.00
''', source: TransactionSource.scan);
        expect(parsed.amountPaise, 48000);
      },
    );

    test('handles Indian digit grouping (lakhs, 2-2-3)', () {
      final parsed = parseReceipt(
        'Bill Amount: Rs. 1,240.00',
        source: TransactionSource.scan,
      );
      expect(parsed.amountPaise, 124000);
    });

    test('supports a trailing currency code with no symbol', () {
      final parsed = parseReceipt(
        'Total Due 480.00 USD',
        source: TransactionSource.scan,
      );
      expect(parsed.amountPaise, 48000);
      expect(parsed.currencyCode, 'USD');
    });

    test('finds nothing in text with no amount at all', () {
      final parsed = parseReceipt(
        'no numbers here',
        source: TransactionSource.share,
      );
      expect(parsed.amountPaise, isNull);
      expect(parsed.currencyCode, isNull);
    });
  });

  group('parseReceipt: date/time', () {
    test('combines a "dd Mon yyyy" date with a 12h time', () {
      final parsed = parseReceipt(
        '₹250 paid to Swiggy\n09 Jul 2026, 8:40 pm',
        source: TransactionSource.share,
      );
      expect(parsed.occurredAt, DateTime(2026, 7, 9, 20, 40));
    });

    test('parses dd-mm-yy with no time as noon', () {
      final parsed = parseReceipt(
        'Rs.500 debited on 10-07-26',
        source: TransactionSource.share,
      );
      expect(parsed.occurredAt, DateTime(2026, 7, 10, 12, 0));
    });

    test('is null when neither a date nor a time is present', () {
      final parsed = parseReceipt(
        'no dates here',
        source: TransactionSource.share,
      );
      expect(parsed.occurredAt, isNull);
    });
  });

  group('parseReceipt: payee', () {
    test('reads "paid to <name>" from shared UPI text', () {
      final parsed = parseReceipt(
        '₹250 paid to Swiggy\n09 Jul 2026, 8:40 pm',
        source: TransactionSource.share,
      );
      expect(parsed.payee, 'Swiggy');
    });

    test('reads "from <name>" for received-money text, as income', () {
      final parsed = parseReceipt(
        'You received ₹1,500.00 from Rahul Sharma\n10 Jul 2026 11:05 AM',
        source: TransactionSource.share,
      );
      expect(parsed.payee, 'Rahul Sharma');
      expect(parsed.type, TransactionType.income);
    });

    test('does not mistake a bank-SMS source account for the payee', () {
      final parsed = parseReceipt(
        'Rs.500 debited from A/c XX1234\nto VPA bigbasket@icici on 10-07-26',
        source: TransactionSource.share,
      );
      expect(parsed.payee, 'bigbasket@icici');
    });

    test('falls back to the first line for an OCR receipt', () {
      final parsed = parseReceipt('''
Swiggy
Total ₹480.00
''', source: TransactionSource.scan);
      expect(parsed.payee, 'Swiggy');
    });
  });

  group('parseReceipt: category guess', () {
    test('guesses food for a known food-delivery merchant', () {
      final parsed = parseReceipt(
        '₹250 paid to Swiggy',
        source: TransactionSource.share,
      );
      expect(parsed.categoryGuess, 'food');
    });

    test('guesses groceries for a known grocery merchant', () {
      final parsed = parseReceipt(
        'Rs.500 debited from A/c XX1234\nto VPA bigbasket@icici on 10-07-26',
        source: TransactionSource.share,
      );
      expect(parsed.categoryGuess, 'grocer');
    });

    test('is null for an unrecognized merchant', () {
      final parsed = parseReceipt(
        '₹250 paid to Some Random Shop',
        source: TransactionSource.share,
      );
      expect(parsed.categoryGuess, isNull);
    });
  });

  group('parseReceipt: source and receiptPath', () {
    test('carries through the given source and receiptPath', () {
      final parsed = parseReceipt(
        '₹250 paid to Swiggy',
        source: TransactionSource.scan,
        receiptPath: '/tmp/receipt.jpg',
      );
      expect(parsed.source, TransactionSource.scan);
      expect(parsed.receiptPath, '/tmp/receipt.jpg');
    });

    test('defaults to expense type when there is no income language', () {
      final parsed = parseReceipt(
        '₹250 paid to Swiggy',
        source: TransactionSource.share,
      );
      expect(parsed.type, TransactionType.expense);
    });

    test('parses a CRED-style UPI payment screenshot (vendor/amount/time)', () {
      const text =
          "S\n"
          "Staples Enterprises\n"
          "₹80\n"
          "SUCCESSFUL\n"
          "04:48pm, 10th jul'26\n"
          "Paid via CRED\n"
          "BANK OF INDIA\n"
          "XXXXXXXXXXX3847 UPI\n"
          "payment initiated from your BANK OF INDIA account\n"
          "amount deducted from Priyanshu's bank\n"
          "paying them again?\n"
          "send money to Staples Enterprises instantly\n"
          "CRED transaction ID\n";
      final parsed = parseReceipt(text, source: TransactionSource.share);
      expect(parsed.amountPaise, 8000);
      expect(parsed.payee, 'Staples Enterprises');
      expect(parsed.occurredAt?.day, 10);
      expect(parsed.occurredAt?.hour, 16);
    });

    test(
      'picks the amount over a masked account number when the ₹ is dropped',
      () {
        const text =
            "Staples Enterprises\n"
            "80\n"
            "04:48pm, 10th jul'26\n"
            "XXXXXXXXXXX3847 UPI\n"
            "send money to Staples Enterprises instantly\n";
        final parsed = parseReceipt(text, source: TransactionSource.share);
        expect(parsed.amountPaise, 8000);
        expect(parsed.payee, 'Staples Enterprises');
      },
    );

    test('parses a Google Pay share filename for amount and payer', () {
      // GPay names the shared image with the details in the file name itself,
      // e.g. "1783148363 - 300.00 From Manali garge on Google Pay.png"; we
      // parse the name, not the pixels (no OCR).
      const name = '1783148363 - 300.00 From Manali garge on Google Pay';
      final parsed = parseReceipt(name, source: TransactionSource.share);
      expect(parsed.amountPaise, 30000);
      expect(parsed.payee, 'Manali garge');
    });
  });

  group('parseReceipt: adversarial input stays fast', () {
    final shapes = <String, String>{
      'one long digit run': '1' * 16000,
      'digit run then total': 'total ${'1' * 16000}',
      'comma groups': '1,${'11,' * 5300}',
      'blank lines': '\n' * 16000,
      'mask chars': 'x' * 16000,
      'send money repeats': 'send money to x ' * 1000,
      'trailing punctuation payee': 'paid to ${'.,' * 8000}x',
      'currency markers': 'Rs ' * 5000,
    };

    for (final entry in shapes.entries) {
      test('16k chars of ${entry.key} parses in well under 200 ms', () {
        final watch = Stopwatch()..start();
        parseReceipt(entry.value, source: TransactionSource.share);
        expect(watch.elapsedMilliseconds, lessThan(200));
      });
    }

    test('a huge digit run no longer overflows to infinity and throws', () {
      expect(
        () => parseReceipt(
          '${'1,11' * 3000} INR',
          source: TransactionSource.share,
        ),
        returnsNormally,
      );
      expect(
        () => parseReceipt('Rs ${'9' * 400}', source: TransactionSource.share),
        returnsNormally,
      );
    });

    test('shared text is capped before parsing', () {
      final draft = buildDraftFromText(
        '${'a' * maxSharedTextLength}\nTotal Rs. 99',
        source: TransactionSource.share,
      );
      expect(draft.amountPaise, isNull);
    });

    test('shared text under the cap is parsed whole', () {
      final draft = buildDraftFromText(
        'Total Rs. 99',
        source: TransactionSource.share,
      );
      expect(draft.amountPaise, 9900);
    });
  });

  group('resolveCategoryId', () {
    final categories = [
      _category(1, 'Food & Dining'),
      _category(2, 'Transport'),
      _category(3, 'Groceries'),
      _category(4, 'Other'),
    ];

    test('matches a guess keyword against a real category name', () {
      expect(resolveCategoryId('food', categories), 1);
      expect(resolveCategoryId('grocer', categories), 3);
    });

    test('returns null for a guess with no matching category', () {
      expect(resolveCategoryId('entertain', categories), isNull);
    });

    test('returns null when there is no guess at all', () {
      expect(resolveCategoryId(null, categories), isNull);
    });
  });
}
