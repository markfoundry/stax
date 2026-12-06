import 'package:drift/drift.dart' show Value;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/capture/capture_service.dart';
import 'package:stax/services/capture/capture_sync.dart';
import 'package:stax/services/capture/history_import.dart';
import 'package:stax/services/capture/sms_parser.dart';
import 'package:stax/services/capture_native/sms_capture_channel.dart';
import 'package:stax/state/capture_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/pending/pending_screen.dart';
import 'package:stax/ui/screens/settings/auto_capture_screen.dart';
import 'package:stax/ui/screens/settings/merchant_rules_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'package:stax/utils/sms_capture_switch.dart';

import 'test_utils.dart';

class FakeChannel extends SmsCaptureChannel {
  FakeChannel({this.grant = true});
  bool grant;
  final queue = <Map<String, Object?>>[];
  final enabledCalls = <bool>[];
  int peeks = 0;
  int acks = 0;
  int requests = 0;
  bool readGrant = true;
  String? readError;
  final inbox = <Map<String, Object?>>[];
  int? sinceMs;
  Completer<void>? readGate;

  @override
  bool get isSupported => true;
  @override
  Future<void> setEnabled(bool enabled) async => enabledCalls.add(enabled);
  @override
  Future<bool> hasReceivePermission() async => grant;
  int settingsOpens = 0;
  @override
  Future<void> openAppSettings() async => settingsOpens++;
  @override
  Future<bool> requestReceivePermission() async {
    requests++;
    return grant;
  }

  @override
  Future<bool> requestReadPermission() async {
    if (readError case final code?) throw PlatformException(code: code);
    return readGrant;
  }

  /// Like native: only messages received at or after [sinceMs].
  @override
  Future<List<Map<String, Object?>>> readInbox(int sinceMs) async {
    this.sinceMs = sinceMs;
    await readGate?.future;
    return [
      for (final m in inbox)
        if ((m['receivedAtMs']! as int) >= sinceMs) m,
    ];
  }

  @override
  Future<List<Map<String, Object?>>> peekQueue() async {
    peeks++;
    return [...queue];
  }

  @override
  Future<void> ackQueue(List<Map<String, Object?>> entries) async {
    acks++;
    queue.removeWhere(entries.contains);
  }
}

/// Simulates a crash or DB error after the native queue was read.
class FailingService extends CaptureService {
  FailingService(super.db);

  @override
  Future<IngestResult> ingest(List<RawSms> messages) =>
      Future.error(StateError('disk full'));
}

Map<String, Object?> sms(
  String body, {
  String sender = 'AX-HDFCBK',
  DateTime? at,
}) => {
  'sender': sender,
  'body': body,
  'receivedAtMs': (at ?? DateTime(2026, 11, 8, 10, 30)).millisecondsSinceEpoch,
};

const debitZomato =
    'Rs 320.00 debited from A/c XX1234 to VPA zomato@hdfcbank '
    '(UPI Ref 223456789012).';

const debitSwiggy =
    'Rs 450.00 debited from A/c XX1234 on 08-11-26 to VPA swiggy@icici '
    '(UPI Ref 123456789012). Not you? Call 18002586161';

// Tests marked `skip: !kSmsCapture` reach the SMS screens through the app's
// own gates, which are compiled in only with the define:
//   flutter test --dart-define=STAX_SMS_CAPTURE=true

void main() {
  late AppDatabase db;
  late FakeChannel channel;
  late CaptureService service;

  setUp(() {
    db = openTestDatabase(seed: true);
    channel = FakeChannel();
    service = CaptureService(db);
  });
  tearDown(() => db.close());

  Future<void> enable() => db.settingsRepository.updateSettings(
    const SettingsCompanion(smsCaptureEnabled: Value(true)),
  );

  CaptureSync sync() => CaptureSync(
    service: service,
    channel: channel,
    settings: db.settingsRepository,
  );

  Future<List<PendingCapture>> rows() => db.select(db.pendingCaptures).get();

  /// [media] adjusts the platform settings (text scale, reduced motion).
  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    MediaQueryData Function(MediaQueryData)? media,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          smsCaptureChannelProvider.overrideWithValue(channel),
          // These tests cover the SMS screens, so the switch is on here.
          // The off side is test/sms_capture_switch_test.dart.
          smsCaptureFeatureProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: home,
          builder: media == null
              ? null
              : (context, child) => MediaQuery(
                  data: media(MediaQuery.of(context)),
                  child: child!,
                ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> teardownTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  group('CaptureSync', () {
    test('flag off: never reads the native queue', () async {
      channel.queue.add(sms(debitSwiggy));
      expect(await sync().sync(), isNull);
      expect(channel.peeks, 0);
      expect(await rows(), isEmpty);
    });

    test(
      'flag on: ingests into Pending then acks, concurrent calls share a run',
      () async {
        await enable();
        channel.queue.add(sms(debitSwiggy));
        final s = sync();
        final results = await Future.wait([s.sync(), s.sync()]);
        expect((channel.peeks, channel.acks), (1, 1));
        expect(channel.queue, isEmpty);
        expect(results.first?.pending, 1);
        final row = (await rows()).single;
        expect(row.status, CaptureStatus.pending);
        expect(row.rawText, isNull);
      },
    );

    test('a failed ingest acks nothing, so the next sync retries', () async {
      await enable();
      channel.queue.add(sms(debitSwiggy));
      final failing = CaptureSync(
        service: FailingService(db),
        channel: channel,
        settings: db.settingsRepository,
      );
      expect(await failing.sync(), isNull);
      expect(channel.acks, 0);
      expect(channel.queue, hasLength(1));

      expect((await sync().sync())?.pending, 1);
      expect(channel.queue, isEmpty);
    });

    test('sync wipes raw text left by older builds, even when off', () async {
      await db
          .into(db.pendingCaptures)
          .insert(
            PendingCapturesCompanion.insert(
              fingerprint: 'legacy',
              status: CaptureStatus.pending,
              rawText: const Value('Rs 1 debited'),
              sender: 'AX-HDFCBK',
              amountPaise: 100,
              type: TransactionType.expense,
              occurredAt: DateTime(2026, 11, 8),
            ),
          );
      await sync().sync();
      expect((await rows()).single.rawText, isNull);
    });

    test('reassertEnabled mirrors the saved flag natively', () async {
      await sync().reassertEnabled();
      await enable();
      await sync().reassertEnabled();
      expect(channel.enabledCalls, [false, true]);
    });
  });

  group('PendingScreen', () {
    Future<void> seed(String body) async {
      await enable();
      channel.queue.add(sms(body));
      await sync().sync();
    }

    testWidgets('debit row reads amount, word, merchant and account', (
      tester,
    ) async {
      await seed(debitSwiggy);
      await pump(tester, const PendingScreen());
      expect(find.text('Debit'), findsOneWidget);
      expect(find.textContaining('Account ...1234'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('Add confirms with the trust switch and clears raw text', (
      tester,
    ) async {
      await seed(debitSwiggy);
      await pump(tester, const PendingScreen());
      final id = (await rows()).single.id;
      await tester.tap(find.byKey(ValueKey('pending-$id-auto-add-switch')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('pending-$id-add-btn')));
      await tester.pumpAndSettle();
      // New last-4 with several accounts: asked once, then remembered.
      expect(find.text('Which account ends in 1234?'), findsOneWidget);
      await tester.tap(find.text('Bank'));
      await tester.pumpAndSettle();
      expect(await service.linkedAccountId('1234'), isNotNull);

      final row = (await rows()).single;
      expect(row.status, CaptureStatus.confirmed);
      expect(row.rawText, isNull);
      final rule = await db.select(db.merchantRules).getSingle();
      expect(rule.autoAdd, isTrue);
      final tx = await db.transactionRepository.getAll();
      expect(tx.where((t) => t.source == TransactionSource.sms), hasLength(1));
      expect(find.text('Nothing to review'), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('Edit saves, closes and trusts in one confirm', (tester) async {
      tester.view.physicalSize = const Size(1080, 7200);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await seed(debitSwiggy);
      await pump(tester, const PendingScreen());
      final id = (await rows()).single.id;
      await tester.tap(find.byKey(ValueKey('pending-$id-auto-add-switch')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('pending-$id-more-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pumpAndSettle();

      final row = (await rows()).single;
      expect(row.status, CaptureStatus.confirmed);
      final tx = (await db.transactionRepository.getAll()).single;
      expect(row.transactionId, tx.id);
      expect(tx.source, TransactionSource.sms);
      expect((await db.select(db.merchantRules).getSingle()).autoAdd, isTrue);
      await teardownTree(tester);
    });

    testWidgets('Edit starts from the card category and linked account', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 7200);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await seed(
        'Rs 99.00 debited from A/c XX1234 to VPA ravi@okaxis '
        '(UPI Ref 323456789012).',
      );
      final account = (await db.select(db.accounts).get()).last;
      await db
          .into(db.captureAccountLinks)
          .insert(
            CaptureAccountLinksCompanion.insert(
              last4: '1234',
              accountId: account.id,
            ),
          );
      await pump(tester, const PendingScreen());
      final id = (await rows()).single.id;
      await tester.tap(find.byKey(ValueKey('pending-$id-more-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pumpAndSettle();

      final tx = (await db.transactionRepository.getAll()).single;
      final other = (await db.categoryRepository.getAll()).firstWhere(
        (c) => c.name == 'Other',
      );
      expect((tx.categoryId, tx.accountId), (other.id, account.id));
      await teardownTree(tester);
    });

    testWidgets('a recent auto-add can be undone from To review', (
      tester,
    ) async {
      await seed(debitSwiggy);
      final category = (await db.categoryRepository.getAll()).first;
      await service.confirm(
        (await rows()).single.id,
        categoryId: category.id,
        trustMerchant: true,
      );
      channel.queue.add(
        sms(
          'Rs 460.00 debited from A/c XX1234 to VPA swiggy@icici '
          '(UPI Ref 123456789099).',
          at: DateTime.now(),
        ),
      );
      expect((await sync().sync())?.autoAdded, 1);
      final auto = (await rows()).last;

      await pump(tester, const PendingReviewCard());
      expect(find.text('1 added automatically'), findsOneWidget);
      await pump(tester, const PendingScreen());
      expect(find.text('Added automatically'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('pending-${auto.id}-undo-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('pending-${auto.id}')), findsOneWidget);
      expect(find.text('Added automatically'), findsNothing);
      final rule = await db.select(db.merchantRules).getSingle();
      expect(rule.autoAdd, isFalse);
      await teardownTree(tester);
    }, skip: !kSmsCapture);

    testWidgets('a flagged card offers no auto-add, only a caution', (
      tester,
    ) async {
      await seed(debitSwiggy);
      await (db.update(
        db.pendingCaptures,
      )).write(const PendingCapturesCompanion(heldReason: Value('New sender')));
      await pump(tester, const PendingScreen());
      final id = (await rows()).single.id;
      expect(find.byKey(ValueKey('pending-$id-auto-add-switch')), findsNothing);
      expect(find.text('Check this one before adding'), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('Dismiss and Not a transaction clear raw text', (tester) async {
      await seed(debitSwiggy);
      await pump(tester, const PendingScreen());
      final id = (await rows()).single.id;
      await tester.tap(find.byKey(ValueKey('pending-$id-more-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not a transaction'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final row = (await rows()).single;
      expect(row.status, CaptureStatus.dismissed);
      expect(row.rawText, isNull);
      final rule = await db.select(db.merchantRules).getSingle();
      expect(rule.kind, MerchantRuleKind.ignore);
      await teardownTree(tester);
    });

    testWidgets('transfer row offers Skip first and skipping dismisses', (
      tester,
    ) async {
      await seed(
        'Rs 12,000.00 debited from A/c XX1234 towards credit card bill '
        'payment. Not you? Call 18002586161',
      );
      final row = (await rows()).single;
      expect(row.status, CaptureStatus.skipSuggested);
      await pump(tester, const PendingScreen());
      expect(
        find.text('Looks like a card bill or transfer: skip?'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(ValueKey('pending-${row.id}-skip-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final after = (await rows()).single;
      expect(after.status, CaptureStatus.dismissed);
      expect(after.rawText, isNull);
      await teardownTree(tester);
    });

    testWidgets('review card hidden at 0 and shows the count', (tester) async {
      await pump(tester, const Scaffold(body: PendingReviewCard()));
      expect(find.textContaining('to review'), findsNothing);
      await seed(debitSwiggy);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('1 to review'), findsOneWidget);
      await teardownTree(tester);
    }, skip: !kSmsCapture);
  });

  group('AutoCaptureScreen', () {
    Future<void> turnOn(WidgetTester tester) async {
      await pump(tester, const AutoCaptureScreen());
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-enable-switch')),
      );
      await tester.pumpAndSettle();
      expect(find.text(disclosureText), findsWidgets);
    }

    Future<bool> flag() async =>
        (await db.settingsRepository.getSettings()).smsCaptureEnabled;

    testWidgets('disclosure first; Agree asks permission and enables', (
      tester,
    ) async {
      await turnOn(tester);
      expect(channel.requests, 0);
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-disclosure-agree-btn')),
      );
      await tester.pumpAndSettle();
      expect(channel.requests, 1);
      expect(await flag(), isTrue);
      expect(channel.enabledCalls, [true]);
      await teardownTree(tester);
    });

    testWidgets('Not now asks nothing and stays off', (tester) async {
      await turnOn(tester);
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-disclosure-cancel-btn')),
      );
      await tester.pumpAndSettle();
      expect(channel.requests, 0);
      expect(await flag(), isFalse);
      await teardownTree(tester);
    });

    testWidgets('denied permission keeps it off and explains why', (
      tester,
    ) async {
      channel.grant = false;
      await turnOn(tester);
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-disclosure-agree-btn')),
      );
      await tester.pumpAndSettle();
      expect(await flag(), isFalse);
      expect(channel.enabledCalls, isEmpty);
      expect(find.byKey(const ValueKey('auto-capture-denied')), findsOneWidget);
      expect(find.text('SMS permission is off'), findsOneWidget);
      expect(find.text('Needs SMS permission'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-open-settings-btn')),
      );
      expect(channel.settingsOpens, 1);
      await teardownTree(tester);
    });

    testWidgets('revoked permission says so and locks the import', (
      tester,
    ) async {
      await enable();
      channel.grant = false;
      await pump(tester, const AutoCaptureScreen());
      expect(find.text('On, but SMS permission is off'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('auto-capture-open-settings-btn')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const ValueKey('auto-capture-import-btn')),
            )
            .onPressed,
        isNull,
      );
      await teardownTree(tester);
    });
  });

  group('History import', () {
    final now = DateTime(2026, 11, 11, 13, 0);

    Future<HistoryImportOutcome> run() =>
        importSmsHistory(channel: channel, service: service, now: now);

    test('reads exactly 90 days back; older SMS stay out', () async {
      await enable();
      channel.inbox.addAll([
        sms(debitSwiggy, at: now.subtract(const Duration(days: 89))),
        sms(debitZomato, at: now.subtract(const Duration(days: 91))),
      ]);

      final outcome = await run();

      expect(
        channel.sinceMs,
        now.subtract(historyWindow).millisecondsSinceEpoch,
      );
      expect((outcome.found, outcome.result?.pending), (1, 1));
      expect((await rows()).single.amountPaise, 45000);
      final settings = await db.settingsRepository.getSettings();
      expect(settings.smsHistoryImportedAt, isNotNull);
    });

    test('denied or busy reads nothing and stamps nothing', () async {
      await enable();
      channel.readGrant = false;
      expect((await run()).problem, HistoryImportProblem.denied);
      channel.readError = 'BUSY';
      expect((await run()).problem, HistoryImportProblem.busy);
      expect(channel.sinceMs, isNull);
      final settings = await db.settingsRepository.getSettings();
      expect(settings.smsHistoryImportedAt, isNull);
    });

    test('native NO_PERMISSION and READ_FAILED are reported', () async {
      await enable();
      channel.readError = 'NO_PERMISSION';
      expect((await run()).problem, HistoryImportProblem.denied);
      channel.readError = 'READ_FAILED';
      expect((await run()).problem, HistoryImportProblem.failed);
    });

    Finder button() => find.byKey(const ValueKey('auto-capture-import-btn'));
    String result(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('auto-capture-import-result')))
        .data!;

    Future<void> importNow(WidgetTester tester) async {
      await tester.tap(button());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-import-confirm-agree-btn')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Not now reads nothing and stamps nothing', (tester) async {
      await enable();
      await pump(tester, const AutoCaptureScreen());
      await tester.tap(button());
      await tester.pumpAndSettle();
      expect(find.text(importText), findsNWidgets(2));
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-import-confirm-cancel-btn')),
      );
      await tester.pumpAndSettle();
      expect(channel.sinceMs, isNull);
      final settings = await db.settingsRepository.getSettings();
      expect(settings.smsHistoryImportedAt, isNull);
      expect(
        find.byKey(const ValueKey('auto-capture-import-result')),
        findsNothing,
      );
      await teardownTree(tester);
    });

    testWidgets('disabled until capture is on', (tester) async {
      await pump(tester, const AutoCaptureScreen());
      expect(tester.widget<ButtonStyleButton>(button()).onPressed, isNull);
      expect(find.text('Turn on Capture bank SMS first'), findsOneWidget);
      expect(find.text(importText), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('fits a 360dp phone at 2x text', (tester) async {
      await enable();
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        const AutoCaptureScreen(),
        media: (m) => m.copyWith(textScaler: const TextScaler.linear(2)),
      );
      await importNow(tester);
      expect(find.text('Import again'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownTree(tester);
    });

    testWidgets('imports, summarises, and a re-run adds nothing twice', (
      tester,
    ) async {
      await enable();
      final recent = DateTime.now().subtract(const Duration(days: 3));
      channel.inbox.addAll([
        sms(debitSwiggy, at: recent),
        sms(debitZomato, at: recent.add(const Duration(hours: 2))),
      ]);
      await pump(tester, const AutoCaptureScreen());
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await importNow(tester);
      expect(result(tester), '2 to review, 0 skipped as duplicates');
      expect(
        tester.getSemantics(
          find.byKey(const ValueKey('auto-capture-import-result')),
        ),
        isSemantics(isLiveRegion: true),
      );
      expect(find.text('Last import: Today'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('auto-capture-import-review-btn')),
        findsOneWidget,
      );
      final since = DateTime.fromMillisecondsSinceEpoch(channel.sinceMs!);
      expect(
        DateTime.now().difference(since) - historyWindow,
        lessThan(const Duration(seconds: 5)),
      );

      await importNow(tester);
      expect(result(tester), '0 to review, 2 skipped as duplicates');
      expect(await rows(), hasLength(2));
      await teardownTree(tester);
    });

    testWidgets('nothing found, denied and busy each explain themselves', (
      tester,
    ) async {
      await enable();
      await pump(tester, const AutoCaptureScreen());
      await importNow(tester);
      expect(result(tester), 'No bank SMS found in the last 90 days.');

      channel.readError = 'BUSY';
      await importNow(tester);
      expect(result(tester), startsWith('Another permission prompt'));

      // Denial is told once, in the status row, with the settings button.
      channel
        ..readError = null
        ..readGrant = false;
      await importNow(tester);
      expect(find.text('On, but SMS permission is off'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('auto-capture-open-settings-btn')),
        findsOneWidget,
      );
      expect(find.text('Needs SMS permission'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('auto-capture-import-result')),
        findsNothing,
      );
      await teardownTree(tester);
    });

    Future<void> loading(WidgetTester tester, {required bool reduce}) async {
      await enable();
      channel.readGate = Completer<void>();
      await pump(
        tester,
        const AutoCaptureScreen(),
        media: (m) => m.copyWith(disableAnimations: reduce),
      );
      await tester.tap(button());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('auto-capture-import-confirm-agree-btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Importing...'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(button()).onPressed, isNull);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('auto-capture-enable-switch')),
            )
            .onChanged,
        isNull,
      );
      expect(
        find.byType(CircularProgressIndicator),
        reduce ? findsNothing : findsOneWidget,
      );
      channel.readGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Importing...'), findsNothing);
      await teardownTree(tester);
    }

    testWidgets('loading state blocks both actions', (tester) async {
      await loading(tester, reduce: false);
    });

    testWidgets('reduced motion shows no spinner while loading', (
      tester,
    ) async {
      await loading(tester, reduce: true);
    });
  });

  group('MerchantRulesScreen', () {
    testWidgets('empty state, reached from Auto-capture', (tester) async {
      await pump(tester, const AutoCaptureScreen());
      await tester.tap(find.byKey(const ValueKey('auto-capture-rules-tile')));
      await tester.pumpAndSettle();
      expect(find.text('No merchant rules yet'), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('toggles auto-add and forgets a rule', (tester) async {
      final food = (await db.categoryRepository.getAll()).firstWhere(
        (c) => c.name == 'Food & Dining',
      );
      await db.batch(
        (b) => b.insertAll(db.merchantRules, [
          MerchantRulesCompanion.insert(
            merchantKey: 'swiggy',
            kind: MerchantRuleKind.category,
            categoryId: Value(food.id),
            autoAdd: const Value(true),
            trustedSender: const Value('HDFCBK'),
          ),
          MerchantRulesCompanion.insert(
            merchantKey: 'dream11',
            kind: MerchantRuleKind.ignore,
          ),
        ]),
      );
      await pump(tester, const MerchantRulesScreen());
      expect(find.text('Food & Dining, trusted from HDFCBK'), findsOneWidget);
      expect(find.text('Always skipped'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.tap(
        find.byKey(const ValueKey('merchant-rule-autoadd-swiggy')),
      );
      await tester.pumpAndSettle();
      Future<List<MerchantRule>> rules() => db.select(db.merchantRules).get();
      expect(
        (await rules()).firstWhere((r) => r.merchantKey == 'swiggy').autoAdd,
        isFalse,
      );

      await tester.tap(
        find.byKey(const ValueKey('merchant-rule-delete-dream11')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forget'));
      await tester.pumpAndSettle();
      expect((await rules()).map((r) => r.merchantKey), ['swiggy']);
      expect(find.text('Always skipped'), findsNothing);
      await teardownTree(tester);
    });
  });
}
