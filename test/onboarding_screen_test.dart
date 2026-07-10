// Exercises the first-run gate in main.dart's _RootRouter end to end: a
// fresh database (onboardingComplete defaults to false) should show
// onboarding, and finishing it should persist the choices and land on Home
// with no further navigation call from the onboarding screen itself.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/main.dart';
import 'package:stax/state/database_providers.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  // Same rationale as widget_test.dart: drift's watch() streams stay open
  // indefinitely, so pumpAndSettle is only safe once the tree is torn down.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'first run shows onboarding, then lands on Home with the chosen name and currency',
    (tester) async {
      db = openTestDatabase(seed: true);
      // Home's content is taller than the default test surface - see
      // widget_test.dart for why this is needed once onboarding finishes.
      tester.view.physicalSize = const Size(1080, 7200);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const StaxApp(),
        ),
      );
      await settle(tester);

      // 1. Welcome.
      expect(find.text('Get started'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('onboarding-get-started-btn')),
      );
      await settle(tester);

      // 2. Name.
      await tester.enterText(
        find.byKey(const ValueKey('onboarding-name-field')),
        'Aarav',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('onboarding-name-continue-btn')),
      );
      await settle(tester);

      // 3. Currency - switch off the INR default.
      expect(find.text('Make it yours'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-currency-row')));
      await settle(tester);
      await tester.tap(find.text('US Dollar'));
      await settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('onboarding-currency-continue-btn')),
      );
      await settle(tester);

      // 4. Done - confirms with the name just entered.
      expect(find.textContaining('Aarav'), findsWidgets);
      await tester.tap(
        find.byKey(const ValueKey('onboarding-start-tracking-btn')),
      );
      await settle(tester);
      await settle(
        tester,
      ); // extra: DB write -> stream -> AnimatedSwitcher fade.

      // Lands on Home; greeting reflects the stored name, no hardcoded
      // placeholder left over.
      expect(find.text('Hi, Aarav'), findsOneWidget);
      expect(find.text('Hi Priyanshu'), findsNothing);

      final settings = await db.settingsRepository.getSettings();
      expect(settings.displayName, 'Aarav');
      expect(settings.currencyCode, 'USD');
      expect(settings.onboardingComplete, isTrue);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('a completed onboarding is skipped on the next launch', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await db.settingsRepository.updateSettings(
      SettingsCompanion(
        displayName: const Value('Meera'),
        onboardingComplete: const Value(true),
      ),
    );
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const StaxApp(),
      ),
    );
    await settle(tester);

    expect(find.text('Get started'), findsNothing);
    expect(find.text('Hi, Meera'), findsOneWidget);

    await drainPendingTimers(tester);
  });
}
