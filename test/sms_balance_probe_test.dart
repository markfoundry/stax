import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/capture/sms_parser.dart';

ParsedCapture? _parse(String body, {String sender = 'AX-HDFCBK'}) => parseSms(
  RawSms(sender: sender, body: body, receivedAt: DateTime(2026, 11, 8, 10, 30)),
);

void main() {
  group('a balance or limit word before the real amount in one sentence', () {
    test('Avl Bal ahead of the debit verb', () {
      final p = _parse(
        'A/c XX1234 with Avl Bal Rs 10,000.00 is debited for Rs 500.00 at '
        'SWIGGY on 08-11-26.',
      );
      expect(p, isNotNull);
      expect(p!.amountPaise, 50000);
      expect(p.type, TransactionType.expense);
    });

    test('available limit ahead of the spend', () {
      final p = _parse(
        'Card XX9876 with available limit Rs 45,000 used for Rs 1,250 at '
        'AMAZON on 08-11-26.',
      );
      expect(p, isNotNull);
      expect(p!.amountPaise, 125000);
      expect(p.accountLast4, '9876');
    });

    test('balance first, credit second', () {
      final p = _parse(
        'Your A/c XX5555 with balance Rs 20,000.00 has been credited with '
        'Rs 3,500.00 by RAHUL on 08-11-26.',
      );
      expect(p, isNotNull);
      expect(p!.amountPaise, 350000);
      expect(p.type, TransactionType.income);
    });

    test('the balance figure alone is still never the amount', () {
      expect(
        _parse('Available balance in A/c XX1234 is Rs 10,000.00.'),
        isNull,
      );
      expect(_parse('Avl Bal: Rs 2,345.00 as on 08-Nov-26.'), isNull);
    });

    test('a balance after the debit stays out of the amount', () {
      final p = _parse(
        'Rs 500.00 debited from A/c XX1234 to SWIGGY on 08-11-26. Avl Bal '
        'Rs 9,500.00.',
      );
      expect(p!.amountPaise, 50000);
    });
  });

  group('promotions that cite a card number are still ignored', () {
    for (final body in [
      'Congratulations! Cashback of Rs 500 credited to your card XX1234 on '
          'spends this month.',
      'Pre-approved loan of Rs 5,00,000 credited instantly to A/c XX1234. '
          'Apply now.',
      'Limited period: Rs 250 credited to your card ending 1234 when you '
          'shop. Win more.',
    ]) {
      test(body.substring(0, 28), () => expect(_parse(body), isNull));
    }
  });
}
