import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/capture/sms_parser.dart';

import 'sms_corpus.dart';
import 'sms_corpus_extra.dart';

final _received = DateTime(2026, 11, 8, 10, 30);

ParsedCapture? _parse(String sender, String body) =>
    parseSms(RawSms(sender: sender, body: body, receivedAt: _received));

void main() {
  group('corpus', () {
    for (final (i, (sender, body, want)) in [
      ...smsCorpus,
      ...smsCorpusExtra,
    ].indexed) {
      test('#$i $sender ${want == null ? 'skipped' : 'parsed'}', () {
        final got = _parse(sender, body);
        if (want == null) {
          expect(got, isNull, reason: body);
          return;
        }
        expect(got, isNotNull, reason: body);
        expect(got!.amountPaise, want.paise, reason: body);
        expect(got.type, want.type, reason: body);
        expect(got.accountLast4, want.last4, reason: body);
        expect(got.looksLikeTransfer, want.transfer, reason: body);
        if (!want.transfer && want.merchant != anyMerchant) {
          expect(got.merchantKey, want.merchant, reason: body);
        }
      });
    }
  });

  test('RawSms.fromMap reads the channel keys', () {
    final sms = RawSms.fromMap({
      'sender': 'AX-HDFCBK',
      'body': 'hi',
      'receivedAtMs': _received.millisecondsSinceEpoch,
    });
    expect(sms.sender, 'AX-HDFCBK');
    expect(sms.body, 'hi');
    expect(sms.receivedAt, _received);
  });

  test('a past date in the text wins, keeping the received time', () {
    final got = _parse(
      'AX-HDFCBK',
      'INR 499.00 debited from A/c XX1234 on 07-11-26 at NETFLIX.',
    )!;
    expect(got.occurredAt, DateTime(2026, 11, 7, 10, 30));
  });

  test('no date in the text falls back to receivedAt', () {
    final got = _parse('AX-HDFCBK', 'Rs 50 debited from A/c XX1234 at KIOSK.')!;
    expect(got.occurredAt, _received);
  });

  test('absurd amounts are rejected, never overflow paise', () {
    for (final digits in [400, 23, 10]) {
      final body = 'Rs ${'9' * digits} debited from A/c XX1234 at SHOP.';
      expect(_parse('AX-HDFCBK', body), isNull, reason: '$digits digits');
    }
    final big = _parse(
      'AX-HDFCBK',
      'Rs 99,99,99,999 debited from A/c XX1234 at SHOP.',
    )!;
    expect(big.amountPaise, 99999999900);
  });

  test('a balance or limit before the amount is not the amount', () {
    for (final lead in ['Avl Lmt Rs 50,000', 'Bal is Rs 9,000', 'Bal: Rs 9']) {
      final body = '$lead. Rs 120 spent on card XX1234 at CAFE.';
      expect(_parse('AX-HDFCBK', body)!.amountPaise, 12000, reason: lead);
    }
  });

  test('a refund line after a debit keeps it a debit', () {
    final got = _parse(
      'AX-HDFCBK',
      'Rs 799 spent on card XX1234 at AMAZON. Any refund takes 5-7 days.',
    )!;
    expect(got.type, TransactionType.expense);
  });

  test('senderHeader drops the route prefix and suffix', () {
    for (final s in ['AX-HDFCBK', 'vm-hdfcbk-s', 'HDFCBK']) {
      expect(senderHeader(s), 'HDFCBK', reason: s);
    }
  });

  group('fingerprint', () {
    test('same alert parsed twice gives the same fingerprint', () {
      const body = 'Rs 50 debited from A/c XX1234 at KIOSK.';
      expect(
        _parse('AX-HDFCBK', body)!.fingerprint,
        _parse('VM-HDFCBK', body)!.fingerprint,
      );
    });

    test('a different amount changes it', () {
      final a = _parse('AX-HDFCBK', 'Rs 50 debited from A/c XX1234 at KIOSK.')!;
      final b = _parse('AX-HDFCBK', 'Rs 51 debited from A/c XX1234 at KIOSK.')!;
      expect(a.fingerprint, isNot(b.fingerprint));
    });
  });
}
