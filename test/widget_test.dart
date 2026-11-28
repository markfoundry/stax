// Smoke test for the real app shell. Deeper behavior (data wiring, save
// flows, filters) belongs in dedicated widget tests per screen; the
// drift repository tests in this same directory remain the ground truth
// for the data layer itself.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/main.dart';
import 'package:stax/state/database_providers.dart';

import 'test_utils.dart';

void main() {
  testWidgets('StaxApp renders Home inside the bottom-nav shell', (
    WidgetTester tester,
  ) async {
    // seed: true so categories/accounts exist (like a real fresh install);
    // deliberately not calling the dev-data seeder here, so this also
    // exercises Home/Transactions' empty states.
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    // This test is about the app shell, not onboarding - skip straight past
    // it (see onboarding_screen_test.dart for that flow).
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(onboardingComplete: Value(true)),
    );

    // Home's content (hero card + donut + recent row) is taller than the
    // default 800x600 test surface, which would otherwise leave the lower
    // sections un-built (sliver virtualization) and unfindable below.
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

    // Deliberately not pumpAndSettle: drift's watch() streams stay open
    // indefinitely, which would make pumpAndSettle hang forever.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // No display name was set, so the header falls back to a time-of-day
    // greeting rather than any hardcoded name.
    expect(
      find.textContaining(RegExp(r'^Good (morning|afternoon|evening)$')),
      findsOneWidget,
    );
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('Insights'), findsOneWidget);
    expect(find.text('Budgets'), findsOneWidget);
    // IndexedStack builds every tab, so both Home's and Transactions' own
    // (deliberately different) empty-state copy are on-tree at once.
    // Only Home is "onstage" per IndexedStack's own debugVisitOnstageChildren
    // override (it only visits the selected index) - finders default to
    // skipOffstage: true, so Transactions/Analytics/Budgets' own empty
    // states aren't reachable from here even though they're built. See
    // transactions_screen_test.dart / analytics_screen_test.dart for those.
    expect(find.text('No spends yet'), findsOneWidget);
    expect(find.text('Tap + to add your first'), findsOneWidget);

    // Dispose the tree (and with it every drift watch() subscription -
    // Home's and, since IndexedStack builds every tab eagerly,
    // Transactions' too) while still inside the test body. Each
    // subscription schedules a zero-duration cleanup timer on cancel;
    // pumpAndSettle is safe here (unlike right after pumpWidget above)
    // because there's no real UI/animation left to make it hang - it just
    // drains those one-shot timers. Otherwise the framework's implicit
    // teardown disposes everything *after* the test body returns, with no
    // chance to pump, and fails on "A Timer is still pending even after the
    // widget tree was disposed."
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
