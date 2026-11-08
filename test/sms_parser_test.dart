import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/capture/sms_parser.dart';

import 'sms_corpus.dart';

final _received = DateTime(2026, 11, 8, 10, 30);

ParsedCapture? _parse(String sender, String body) =>
    parseSms(RawSms(sender: sender, body: body, receivedAt: _received));

void main() {
  test('corpus is large and has both positives and negatives', () {
    expect(smsCorpus.length, greaterThanOrEqualTo(60));
    expect(smsCorpus.where((s) => s.$3 == null).length, greaterThan(15));
  });

  group('corpus', () {
    for (final (i, (sender, body, want)) in smsCorpus.indexed) {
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
        if (!want.transfer) {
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

  test('service senders only, never phone numbers', () {
    expect(isServiceSender('AX-HDFCBK'), isTrue);
    expect(isServiceSender('HDFCBK'), isTrue);
    expect(isServiceSender('+919800000001'), isFalse);
    expect(isServiceSender('9800000002'), isFalse);
    expect(isServiceSender(''), isFalse);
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

  group('fingerprint', () {
    test('fnv1a32 matches the reference vectors', () {
      expect(fnv1a32(''), '811c9dc5');
      expect(fnv1a32('a'), 'e40c292c');
      expect(fnv1a32('foobar'), 'bf9cf968');
    });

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
      expect(a.type, TransactionType.expense);
    });
  });

  test('normalizeMerchantKey drops company suffixes and keeps VPAs', () {
    expect(normalizeMerchantKey('Swiggy Pvt Ltd'), 'swiggy');
    expect(normalizeMerchantKey('Shop.Name@OKAXIS'), 'shop.name@okaxis');
    expect(normalizeMerchantKey('  '), isNull);
  });
}
