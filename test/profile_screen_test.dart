// Dedicated widget test for the Profile screen (name + currency edits) -
// see widget_test.dart's header comment on why this can't be exercised
// through the full app shell.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/profile/profile_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  Future<void> pumpProfileScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const ProfileScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('shows a fallback until a name is set, then the edited name', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpProfileScreen(tester);

    expect(find.text('Add your name'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('profile-edit-name')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const ValueKey('profile-name-field')),
      'Priya',
    );
    await tester.tap(find.byKey(const ValueKey('profile-name-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Priya'), findsWidgets);
    expect((await db.settingsRepository.getSettings()).displayName, 'Priya');

    await drainPendingTimers(tester);
  });

  testWidgets('picking a currency persists it and updates the tile', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpProfileScreen(tester);

    expect(find.text('₹ INR'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('profile-currency-tile')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Euro'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('€ EUR'), findsOneWidget);
    expect((await db.settingsRepository.getSettings()).currencyCode, 'EUR');

    await drainPendingTimers(tester);
  });
}
