import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/capture/capture_service.dart';
import 'package:stax/services/capture/sms_parser.dart';

import 'test_utils.dart';

final _at = DateTime(2026, 11, 8, 10, 30);

RawSms _sms(String body, {String sender = 'AX-HDFCBK', DateTime? at}) =>
    RawSms(sender: sender, body: body, receivedAt: at ?? _at);

final _swiggy = _sms(
  'Rs.250.00 debited from A/c **1234 on 08-11-26 to VPA '
  'swiggy.store@axisbank (UPI Ref No 600011112222).',
);
final _swiggyLater = _sms(
  'Rs.180.00 debited from A/c **1234 to VPA swiggy.store@axisbank.',
  at: _at.add(const Duration(days: 2)),
);
final _cardBill = _sms(
  'Rs 2,999 paid to CRED for credit card bill payment from a/c XX5511.',
);

void main() {
  late AppDatabase db;
  late CaptureService service;
  late int foodId;
  late int bankId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    service = CaptureService(db);
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(smsCaptureEnabled: Value(true)),
    );
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    final accounts = await db.accountRepository.getAll();
    bankId = accounts.firstWhere((a) => a.name == 'Bank').id;
  });
  tearDown(() => db.close());

  Future<List<PendingCapture>> inbox() => service.watchPending().first;
  Future<PendingCapture> row(int id) => (db.select(
    db.pendingCaptures,
  )..where((p) => p.id.equals(id))).getSingle();

  test('ingest does nothing while SMS capture is disabled', () async {
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(smsCaptureEnabled: Value(false)),
    );
    final result = await service.ingest([_swiggy]);
    expect(result.pending, 0);
    expect(await db.select(db.pendingCaptures).get(), isEmpty);
  });

  test('a bank alert lands in Pending with parsed fields', () async {
    final result = await service.ingest([_swiggy]);
    expect(result.pending, 1);
    final capture = (await inbox()).single;
    expect(capture.status, CaptureStatus.pending);
    expect(capture.amountPaise, 25000);
    expect(capture.accountLast4, '1234');
    expect(capture.rawText, isNull);
    expect(await service.suggestCategoryId(capture), foodId);
    expect(await service.watchPendingCount().first, 1);
  });

  test('a poison message is skipped and the rest of the batch lands', () async {
    final spoof = _sms('Rs ${'9' * 400} debited from A/c XX1234 at SHOP.');
    final huge = _sms('Rs ${'9' * 23} debited from A/c XX1234 at SHOP.');
    final result = await service.ingest([spoof, huge, _swiggy]);
    expect((result.skipped, result.pending), (2, 1));
    expect((await inbox()).single.amountPaise, 25000);
  });

  test('the same alert twice is stored once', () async {
    final result = await service.ingest([_swiggy, _swiggy]);
    expect(result.pending, 1);
    expect(result.duplicates, 1);
    expect((await service.ingest([_swiggy])).duplicates, 1);
    expect(await db.select(db.pendingCaptures).get(), hasLength(1));
  });

  test('importHistory ingests old alerts and stamps the import time', () async {
    await service.ingest([_swiggy]);

    final result = await service.importHistory([_swiggy, _swiggyLater]);

    expect(result.duplicates, 1);
    expect(result.pending, 1);
    final settings = await db.settingsRepository.getSettings();
    expect(settings.smsHistoryImportedAt, isNotNull);
  });

  test('importHistory never auto-adds, even for a trusted merchant', () async {
    await service.ingest([_swiggy]);
    await service.confirm(
      (await inbox()).single.id,
      categoryId: foodId,
      trustMerchant: true,
    );

    final result = await service.importHistory([_swiggyLater]);

    expect((result.pending, result.autoAdded), (1, 0));
    expect((await inbox()).single.amountPaise, 18000);
    expect(await db.transactionRepository.getAll(), hasLength(1));
  });

  test(
    'rules list, auto-add toggles off and a rule can be forgotten',
    () async {
      await service.ingest([_swiggy]);
      await service.confirm(
        (await inbox()).single.id,
        categoryId: foodId,
        trustMerchant: true,
      );
      final key = (await service.watchRules().first).single.merchantKey;

      await service.setAutoAdd(key, false);
      expect((await service.watchRules().first).single.autoAdd, isFalse);
      expect((await service.ingest([_swiggyLater])).pending, 1);

      await service.deleteRule(key);
      expect(await service.watchRules().first, isEmpty);
    },
  );

  test('OTPs and phone-number senders are skipped', () async {
    final result = await service.ingest([
      _sms('123456 is your OTP for Rs 500 at AMAZON.'),
      _sms(_swiggy.body, sender: '+919800000001'),
    ]);
    expect(result.skipped, 2);
    expect(await db.select(db.pendingCaptures).get(), isEmpty);
  });

  test('a card bill payment is suggested as skip', () async {
    await service.ingest([_cardBill]);
    expect((await inbox()).single.status, CaptureStatus.skipSuggested);
  });

  test('flags an existing same-amount transaction within a day', () async {
    final manualId = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 25000,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: _at.subtract(const Duration(hours: 5)),
      ),
    );
    await service.ingest([_swiggy]);
    expect((await inbox()).single.possibleDuplicateOf, manualId);
  });

  test('confirm creates an sms transaction and clears the raw text', () async {
    await service.ingest([_swiggy]);
    final capture = (await inbox()).single;

    final txId = await service.confirm(
      capture.id,
      categoryId: foodId,
      accountId: bankId,
      note: 'lunch',
    );

    final tx = (await db.transactionRepository.getById(txId))!;
    expect(tx.source, TransactionSource.sms);
    expect(tx.amountPaise, 25000);
    expect(tx.accountId, bankId);
    expect(tx.payee, 'swiggy.store@axisbank');
    expect(tx.note, 'lunch');
    final after = await row(capture.id);
    expect(after.status, CaptureStatus.confirmed);
    expect(after.rawText, isNull);
    expect(after.transactionId, txId);
    expect(await inbox(), isEmpty);
    expect(await service.linkedAccountId('1234'), bankId);
  });

  test('a failed confirm keeps the capture pending', () async {
    await service.ingest([_swiggy]);
    final capture = (await inbox()).single;

    await expectLater(
      service.confirm(capture.id, categoryId: 99999),
      throwsA(anything),
    );

    expect((await row(capture.id)).status, CaptureStatus.pending);
    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(await db.select(db.merchantRules).get(), isEmpty);
  });

  test(
    'a trusted merchant is auto-added next time, without raw text',
    () async {
      await service.ingest([_swiggy]);
      await service.confirm(
        (await inbox()).single.id,
        categoryId: foodId,
        accountId: bankId,
        trustMerchant: true,
      );

      final result = await service.ingest([_swiggyLater]);

      expect(result.autoAdded, 1);
      expect(await inbox(), isEmpty);
      final auto = (await db.select(db.pendingCaptures).get()).last;
      expect(auto.status, CaptureStatus.autoAdded);
      expect(auto.rawText, isNull);
      final tx = (await db.transactionRepository.getById(auto.transactionId!))!;
      expect(tx.amountPaise, 18000);
      expect(tx.categoryId, foodId);
      expect(tx.accountId, bankId);
      expect(tx.source, TransactionSource.sms);
    },
  );

  test(
    'a trusted merchant from a new sender or at 10x waits in Pending',
    () async {
      await service.ingest([_swiggy]);
      await service.confirm(
        (await inbox()).single.id,
        categoryId: foodId,
        trustMerchant: true,
      );
      final later = _swiggyLater.body;
      final result = await service.ingest([
        _sms(later, sender: 'AX-FAKEBK'),
        // Same header without an operator route prefix: not a DLT alert.
        _sms(later, sender: 'HDFCBK', at: _at.add(const Duration(days: 2))),
        _sms(later.replaceFirst('180.00', '2,501.00'), sender: 'VM-HDFCBK-S'),
        _sms(
          later,
          sender: 'VM-HDFCBK-S',
          at: _at.add(const Duration(days: 3)),
        ),
      ]);
      expect((result.pending, result.autoAdded), (3, 1));
      final bare = (await inbox()).singleWhere((c) => c.sender == 'HDFCBK');
      expect(
        (bare.heldReason, bare.possibleDuplicateOf),
        ('New sender for this merchant', null),
      );
      expect((await inbox()).map((c) => c.heldReason).toSet(), {
        'New sender for this merchant',
        'Much larger than usual',
      });
    },
  );

  test('without trust the next alert still waits in Pending', () async {
    await service.ingest([_swiggy]);
    await service.confirm((await inbox()).single.id, categoryId: foodId);
    final result = await service.ingest([_swiggyLater]);
    expect(result.pending, 1);
    expect(await service.suggestCategoryId((await inbox()).single), foodId);
  });

  test('undoAutoAdd deletes the transaction and stops trusting', () async {
    await service.ingest([_swiggy]);
    await service.confirm(
      (await inbox()).single.id,
      categoryId: foodId,
      trustMerchant: true,
    );
    await service.ingest([_swiggyLater]);
    final auto = (await db.select(db.pendingCaptures).get()).last;

    await service.undoAutoAdd(auto.id);

    expect(await db.transactionRepository.getById(auto.transactionId!), isNull);
    expect((await inbox()).single.id, auto.id);
    final rule = await db.select(db.merchantRules).getSingle();
    expect(rule.autoAdd, isFalse);
  });

  test('dismiss clears the raw text and leaves no transaction', () async {
    await service.ingest([_swiggy]);
    final id = (await inbox()).single.id;
    await service.dismiss(id);
    final after = await row(id);
    expect(after.status, CaptureStatus.dismissed);
    expect(after.rawText, isNull);
    expect(await db.transactionRepository.getAll(), isEmpty);
    // A later re-import (e.g. the 90-day history) does not bring it back.
    expect((await service.ingest([_swiggy])).duplicates, 1);
    expect(await inbox(), isEmpty);
  });

  test('Not a transaction teaches an ignore rule for the merchant', () async {
    await service.ingest([_swiggy]);
    await service.markNotTransaction((await inbox()).single.id);

    final result = await service.ingest([_swiggyLater]);

    expect(result.skipped, 1);
    expect(await inbox(), isEmpty);
    final rule = await db.select(db.merchantRules).getSingle();
    expect(rule.kind, MerchantRuleKind.ignore);
  });
}
