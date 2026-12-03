// Cold/warm-start routing coverage for ShareIntentService, using the
// receive_sharing_intent plugin's own setMockValues() test seam (see its
// example app's main.dart for the same pattern). Only text shares are
// exercised here - an image share saves a copy via path_provider, a
// platform channel with no responder in a widget test; that path is
// instead proven by `flutter build apk` actually integrating the native
// plugins.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/services/receipt_scan/share_intent_service.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    db = openTestDatabase(seed: true);
    navigatorKey = GlobalKey<NavigatorState>();
  });

  tearDown(() => db.close());

  Future<void> pumpHarness(WidgetTester tester) async {
    // Same tall surface add_screen tests use - the pushed AddScreen's
    // ListView would otherwise be cut short by sliver virtualization.
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: AppTheme.dark,
          home: const Scaffold(body: SizedBox()),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'cold start: the initial shared text opens a prefilled Add screen',
    (tester) async {
      ReceiveSharingIntent.setMockValues(
        initialMedia: [
          SharedMediaFile(
            path: '₹250 paid to Swiggy\n09 Jul 2026, 8:40 pm',
            type: SharedMediaType.text,
          ),
        ],
        mediaStream: const Stream.empty(),
      );

      await pumpHarness(tester);
      await ShareIntentService(navigatorKey).start();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('New expense'), findsOneWidget);
      expect(find.text('250'), findsOneWidget);
      expect(find.text('Swiggy'), findsOneWidget);

      await drainPendingTimers(tester);
    },
  );

  testWidgets(
    'warm start: shared text arriving on the media stream opens Add',
    (tester) async {
      final controller = StreamController<List<SharedMediaFile>>();
      addTearDown(controller.close);

      ReceiveSharingIntent.setMockValues(
        initialMedia: const [],
        mediaStream: controller.stream,
      );

      await pumpHarness(tester);
      await ShareIntentService(navigatorKey).start();
      await tester.pump();

      controller.add([
        SharedMediaFile(
          path:
              'You received ₹1,500.00 from Rahul Sharma\n10 Jul 2026 11:05 AM',
          type: SharedMediaType.text,
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // The stream (unlike getInitialMedia) delivers via a fire-and-forget
      // listener the test never explicitly awaits, so the push can land a
      // frame later than usual - one more pump settles the page transition.
      await tester.pump();

      expect(find.text('New income'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
      expect(find.text('Rahul Sharma'), findsOneWidget);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('no share payload: Add screen never opens', (tester) async {
    ReceiveSharingIntent.setMockValues(
      initialMedia: const [],
      mediaStream: const Stream.empty(),
    );

    await pumpHarness(tester);
    await ShareIntentService(navigatorKey).start();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('New expense'), findsNothing);
  });
}
