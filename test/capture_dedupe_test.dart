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

const _bankBody =
    'Rs.250.00 debited from A/c **1234 on 08-11-26 to VPA '
    'swiggy.store@axisbank (UPI Ref No 600011112222).';
String _dated(String body) => body.replaceFirst('08-11-26', '10-11-26');

const _walletBody = 'Paid Rs 250 to swiggy.store@axisbank via UPI.';

void main() {
  late AppDatabase db;
  late CaptureService service;
  late int foodId;
  late int incomeId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    service = CaptureService(db);
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(smsCaptureEnabled: Value(true)),
    );
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    incomeId = categories.firstWhere((c) => c.name == 'Income').id;
  });
  tearDown(() => db.close());

  Future<List<PendingCapture>> inbox() => service.watchPending().first;

  Future<void> trustSwiggy() async {
    await service.ingest([_sms(_bankBody)]);
    await service.confirm(
      (await inbox()).single.id,
      categoryId: foodId,
      trustMerchant: true,
    );
  }

  group('the same payment reported twice', () {
    test('one SMS delivered on two operator routes is stored once', () async {
      final result = await service.ingest([
        _sms(_bankBody),
        _sms(_bankBody, sender: 'VM-HDFCBK-S'),
      ]);
      expect((result.pending, result.duplicates), (1, 1));
    });

    test('a redelivery after confirm or dismiss adds nothing', () async {
      await service.ingest([_sms(_bankBody)]);
      await service.confirm((await inbox()).single.id, categoryId: foodId);
      expect((await service.ingest([_sms(_bankBody)])).duplicates, 1);
      expect(await inbox(), isEmpty);
    });

    test(
      'a bank alert and a wallet alert both wait, the second flagged',
      () async {
        final result = await service.ingest([
          _sms(_bankBody),
          _sms(
            _walletBody,
            sender: 'VM-PHONPE',
            at: _at.add(const Duration(seconds: 40)),
          ),
        ]);

        expect(result.pending, 2);
        final rows = await inbox();
        final bank = rows.singleWhere((c) => c.sender == 'AX-HDFCBK');
        final wallet = rows.singleWhere((c) => c.sender == 'VM-PHONPE');
        expect(bank.heldReason, isNull);
        expect(wallet.heldReason, isNotNull);
      },
    );

    test(
      'the flagged twin is never auto-added for a trusted merchant',
      () async {
        await trustSwiggy();
        final later = _at.add(const Duration(days: 2));
        final result = await service.ingest([
          _sms(_dated(_bankBody.replaceFirst('250.00', '180.00')), at: later),
          _sms(
            'Paid Rs 180 to swiggy.store@axisbank via UPI.',
            sender: 'VM-PHONPE',
            at: later.add(const Duration(seconds: 30)),
          ),
        ]);

        expect(result.autoAdded, 1);
        expect(result.pending, 1);
        final twin = (await inbox()).single;
        expect(twin.possibleDuplicateOf, isNotNull);
      },
    );

    test('same amount far apart in time is not flagged', () async {
      await service.ingest([
        _sms(_bankBody),
        _sms(
          _walletBody,
          sender: 'VM-PHONPE',
          at: _at.add(const Duration(minutes: 30)),
        ),
      ]);
      expect((await inbox()).map((c) => c.heldReason), everyElement(isNull));
    });

    test('a credit and a debit of the same amount are not twins', () async {
      await service.ingest([
        _sms(_bankBody),
        _sms(
          'Rs 250.00 received from ravi.k@okaxis in A/c XX1234.',
          sender: 'VM-PHONPE',
          at: _at.add(const Duration(seconds: 40)),
        ),
      ]);
      expect((await inbox()).map((c) => c.heldReason), everyElement(isNull));
    });

    test('two different known accounts are not twins', () async {
      await service.ingest([
        _sms(_bankBody),
        _sms(
          'Rs 250.00 spent on Axis Bank Card XX8899 at KIOSK.',
          sender: 'VM-AXISBK',
          at: _at.add(const Duration(seconds: 40)),
        ),
      ]);
      expect((await inbox()).map((c) => c.heldReason), everyElement(isNull));
    });
  });

  group('auto-add guard', () {
    Future<void> setRule({
      int max = 25000,
      String? sender = 'HDFCBK',
      int? category,
    }) => db
        .into(db.merchantRules)
        .insertOnConflictUpdate(
          MerchantRulesCompanion.insert(
            merchantKey: 'swiggy.store@axisbank',
            kind: MerchantRuleKind.category,
            categoryId: Value(category ?? foodId),
            autoAdd: const Value(true),
            trustedSender: Value(sender),
            maxConfirmedPaise: Value(max),
          ),
        );

    final later = _at.add(const Duration(days: 2));

    test('exactly 10x the largest confirmed amount still auto-adds', () async {
      await setRule();
      final result = await service.ingest([
        _sms(_dated(_bankBody.replaceFirst('250.00', '2,500.00')), at: later),
      ]);
      expect(result.autoAdded, 1);
    });

    test('one paisa above 10x waits in Pending', () async {
      await setRule();
      final result = await service.ingest([
        _sms(_dated(_bankBody.replaceFirst('250.00', '2,500.01')), at: later),
      ]);
      expect((result.autoAdded, result.pending), (0, 1));
      expect((await inbox()).single.heldReason, 'Much larger than usual');
    });

    test('a rule with no confirmed amount never auto-adds', () async {
      await setRule(max: 0);
      final result = await service.ingest([
        _sms(_dated(_bankBody.replaceFirst('250.00', '1.00')), at: later),
      ]);
      expect((result.autoAdded, result.pending), (0, 1));
    });

    test('a rule with no trusted sender never auto-adds', () async {
      await setRule(sender: null);
      final result = await service.ingest([_sms(_dated(_bankBody), at: later)]);
      expect((result.autoAdded, result.pending), (0, 1));
      expect((await inbox()).single.heldReason, 'New sender for this merchant');
    });

    test('the largest confirmed amount only ever grows', () async {
      await service.ingest([_sms(_bankBody)]);
      await service.confirm((await inbox()).single.id, categoryId: foodId);
      await service.ingest([
        _sms(_dated(_bankBody.replaceFirst('250.00', '100.00')), at: later),
      ]);
      await service.confirm((await inbox()).single.id, categoryId: foodId);
      final rule = (await service.watchRules().first).single;
      expect(rule.maxConfirmedPaise, 25000);
    });

    test('an expense-only category is not auto-filled for a credit', () async {
      await setRule();
      final result = await service.ingest([
        _sms(
          'Rs 100.00 credited to A/c XX1234 on 10-11-26 from VPA '
          'swiggy.store@axisbank (UPI Ref No 600011113333).',
          at: later,
        ),
      ]);
      expect((result.autoAdded, result.pending), (0, 1));
    });

    test('an income category still auto-adds a matching credit', () async {
      await setRule(category: incomeId);
      final result = await service.ingest([
        _sms(
          'Rs 100.00 credited to A/c XX1234 on 10-11-26 from VPA '
          'swiggy.store@axisbank (UPI Ref No 600011113333).',
          at: later,
        ),
      ]);
      expect(result.autoAdded, 1);
    });
  });

  test(
    'capture, review, confirm and undo keep one transaction in step',
    () async {
      await service.ingest([_sms(_bankBody)]);
      final capture = (await inbox()).single;
      expect(await db.transactionRepository.getAll(), isEmpty);

      final txId = await service.confirm(
        capture.id,
        categoryId: foodId,
        trustMerchant: true,
      );
      expect(await db.transactionRepository.getAll(), hasLength(1));

      final later = _at.add(const Duration(days: 2));
      await service.ingest([
        _sms(_dated(_bankBody.replaceFirst('250.00', '90.00')), at: later),
      ]);
      final autoId = (await db.select(db.pendingCaptures).get())
          .singleWhere((c) => c.status == CaptureStatus.autoAdded)
          .id;
      expect(await db.transactionRepository.getAll(), hasLength(2));

      await service.undoAutoAdd(autoId);
      final left = await db.transactionRepository.getAll();
      expect(left.map((t) => t.id), [txId]);
      expect((await inbox()).single.amountPaise, 9000);
    },
  );
}
