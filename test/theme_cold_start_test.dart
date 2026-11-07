import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/main.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/settings_providers.dart';

import 'test_utils.dart';

void main() {
  testWidgets('a saved light theme paints the very first frame light', (
    tester,
  ) async {
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(
        themeMode: Value('light'),
        onboardingComplete: Value(true),
      ),
    );

    // Same read main() does before runApp.
    final saved = themeModeFromDb(
      (await db.settingsRepository.getSettings()).themeMode,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          initialThemeModeProvider.overrideWithValue(saved),
        ],
        child: const StaxApp(),
      ),
    );

    // First frame: settingsProvider has not emitted yet.
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  test('a fresh install still defaults to dark', () {
    final db = openTestDatabase();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    expect(container.read(themeModeProvider), ThemeMode.dark);
  });
}
