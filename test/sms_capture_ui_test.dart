import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/capture/capture_service.dart';
import 'package:stax/services/capture/capture_sync.dart';
import 'package:stax/services/capture_native/sms_capture_channel.dart';
import 'package:stax/state/capture_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/pending/pending_screen.dart';
import 'package:stax/ui/screens/settings/auto_capture_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

class FakeChannel extends SmsCaptureChannel {
  FakeChannel({this.grant = true});
  bool grant;
  final queue = <Map<String, Object?>>[];
  final enabledCalls = <bool>[];
  int drains = 0;
  int requests = 0;

  @override
  bool get isSupported => true;
  @override
  Future<void> setEnabled(bool enabled) async => enabledCalls.add(enabled);
  @override
  Future<bool> hasReceivePermission() async => false;
  @override
  Future<bool> requestReceivePermission() async {
    requests++;
    return grant;
  }

  @override
  Future<List<Map<String, Object?>>> drainQueue() async {
    drains++;
    final out = [...queue];
    queue.clear();
    return out;
  }
}

Map<String, Object?> sms(String body, {String sender = 'AX-HDFCBK'}) => {
  'sender': sender,
  'body': body,
  'receivedAtMs': DateTime(2026, 11, 8, 10, 30).millisecondsSinceEpoch,
};

const debitSwiggy =
    'Rs 450.00 debited from A/c XX1234 on 08-11-26 to VPA swiggy@icici '
    '(UPI Ref 123456789012). Not you? Call 18002586161';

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

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          smsCaptureChannelProvider.overrideWithValue(channel),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: home),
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
    test('flag off: never drains the native queue', () async {
      channel.queue.add(sms(debitSwiggy));
      expect(await sync().sync(), isNull);
      expect(channel.drains, 0);
      expect(await rows(), isEmpty);
    });

    test(
      'flag on: drains into Pending once, concurrent calls share a run',
      () async {
        await enable();
        channel.queue.add(sms(debitSwiggy));
        final s = sync();
        final results = await Future.wait([s.sync(), s.sync()]);
        expect(channel.drains, 1);
        expect(results.first?.pending, 1);
        expect((await rows()).single.status, CaptureStatus.pending);
      },
    );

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
    });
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
      expect(find.text('Off'), findsOneWidget);
      await teardownTree(tester);
    });
  });
}
