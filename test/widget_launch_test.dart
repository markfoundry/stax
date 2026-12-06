import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/main.dart';
import 'package:stax/state/capture_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/widget_launch.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/pending/pending_screen.dart';
import 'package:stax/utils/sms_capture_switch.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase(seed: true);
    addTearDown(db.close);
  });

  Future<void> pumpApp(WidgetTester tester) async {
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

  group('stax://pending (the capture notification link)', () {
    Future<void> pumpWith(WidgetTester tester, {required bool feature}) async {
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(onboardingComplete: Value(true)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            smsCaptureFeatureProvider.overrideWithValue(feature),
          ],
          child: const StaxApp(),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('a build without SMS capture ignores it', (tester) async {
      widgetLaunchUri.value = Uri.parse('stax://pending');
      await pumpWith(tester, feature: false);

      expect(find.byType(PendingScreen), findsNothing);
      expect(find.byType(AddScreen), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      // Consumed, so it cannot fire later.
      expect(widgetLaunchUri.value, isNull);
      await disposeApp(tester);
    });

    testWidgets('it is ignored while the app is already running too', (
      tester,
    ) async {
      await pumpWith(tester, feature: false);
      widgetLaunchUri.value = Uri.parse('stax://pending');
      for (var i = 0; i < 3; i++) {
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byType(PendingScreen), findsNothing);
      expect(widgetLaunchUri.value, isNull);
      await disposeApp(tester);
    });

    testWidgets('without the define even an overridden provider cannot open '
        'the inbox; with it, the link opens it', (tester) async {
      widgetLaunchUri.value = Uri.parse('stax://pending');
      await pumpWith(tester, feature: true);

      expect(
        find.byType(PendingScreen),
        kSmsCapture ? findsOneWidget : findsNothing,
      );
      await disposeApp(tester);
    });
  });

  group('WidgetAddRequest.fromUri', () {
    test('a bare stax://add means a plain expense', () {
      final r = WidgetAddRequest.fromUri(Uri.parse('stax://add'))!;
      expect(r.kind, TransactionType.expense);
      expect(r.categoryId, isNull);
    });

    test('reads the kind and the category', () {
      final income = WidgetAddRequest.fromUri(
        Uri.parse('stax://add?kind=income'),
      )!;
      expect(income.kind, TransactionType.income);

      final chip = WidgetAddRequest.fromUri(
        Uri.parse('stax://add?kind=expense&category=12'),
      )!;
      expect(chip.kind, TransactionType.expense);
      expect(chip.categoryId, 12);
    });

    test('ignores junk values and other URIs', () {
      final r = WidgetAddRequest.fromUri(
        Uri.parse('stax://add?kind=bogus&category=abc'),
      )!;
      expect(r.kind, TransactionType.expense);
      expect(r.categoryId, isNull);
      expect(
        WidgetAddRequest.fromUri(
          Uri.parse('stax://add?category=-3'),
        )!.categoryId,
        isNull,
      );
      expect(WidgetAddRequest.fromUri(Uri.parse('stax://pending')), isNull);
      expect(WidgetAddRequest.fromUri(Uri.parse('https://add')), isNull);
    });
  });

  /// Types an amount into the open Add screen, saves, and returns the row.
  Future<Transaction> saveFromAdd(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, '199');
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    return (await db.transactionRepository.getAll()).single;
  }

  Future<int> categoryIdNamed(String name) async =>
      (await db.categoryRepository.getAll())
          .firstWhere((c) => c.name == name)
          .id;

  testWidgets('stax://add?kind=income opens Add on income', (tester) async {
    widgetLaunchUri.value = Uri.parse('stax://add?kind=income');
    await pumpApp(tester);

    expect(find.byType(AddScreen), findsOneWidget);
    expect((await saveFromAdd(tester)).type, TransactionType.income);
    await disposeApp(tester);
  });

  testWidgets('a category chip opens Add with that category selected', (
    tester,
  ) async {
    final transport = await categoryIdNamed('Transport');

    widgetLaunchUri.value = Uri.parse(
      'stax://add?kind=expense&category=$transport',
    );
    await pumpApp(tester);

    expect(find.byType(AddScreen), findsOneWidget);
    final saved = await saveFromAdd(tester);
    expect(saved.type, TransactionType.expense);
    expect(saved.categoryId, transport);
    await disposeApp(tester);
  });

  testWidgets('a running app opens Add on income when the widget is tapped', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byType(AddScreen), findsNothing);

    widgetLaunchUri.value = Uri.parse('stax://add?kind=income');
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.byType(AddScreen), findsOneWidget);
    expect((await saveFromAdd(tester)).type, TransactionType.income);
    await disposeApp(tester);
  });

  testWidgets('a category that is gone falls back to the default', (
    tester,
  ) async {
    widgetLaunchUri.value = Uri.parse('stax://add?kind=expense&category=99999');
    await pumpApp(tester);

    expect(find.byType(AddScreen), findsOneWidget);
    final saved = await saveFromAdd(tester);
    expect(saved.categoryId, isNot(99999));
    expect(saved.type, TransactionType.expense);
    await disposeApp(tester);
  });

  testWidgets('a category of the wrong kind is not preselected', (
    tester,
  ) async {
    final salary = await categoryIdNamed('Income');
    widgetLaunchUri.value = Uri.parse(
      'stax://add?kind=expense&category=$salary',
    );
    await pumpApp(tester);

    final saved = await saveFromAdd(tester);
    expect(saved.categoryId, isNot(salary));
    expect(saved.type, TransactionType.expense);
    await disposeApp(tester);
  });
}
