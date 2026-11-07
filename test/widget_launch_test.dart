import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/main.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/widget_launch.dart';
import 'package:stax/ui/screens/add/add_screen.dart';

import 'test_utils.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(onboardingComplete: Value(true)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const StaxApp(),
      ),
    );
    // Settings load before AppShell mounts; then the post-frame push and
    // the route transition each need their own frames.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  tearDown(() => widgetLaunchUri.value = null);

  testWidgets('stax://add from the widget pill opens Add', (tester) async {
    widgetLaunchUri.value = Uri.parse('stax://add');
    await pumpApp(tester);

    expect(find.byType(AddScreen), findsOneWidget);
    expect(widgetLaunchUri.value, isNull);
    await disposeApp(tester);
  });

  testWidgets('a root widget tap (no add URI) stays on Home', (tester) async {
    widgetLaunchUri.value = Uri();
    await pumpApp(tester);

    expect(find.byType(AddScreen), findsNothing);
    expect(widgetLaunchUri.value, isNull);
    await disposeApp(tester);
  });
}
