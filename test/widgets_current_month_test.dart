// Browsing a past month on Home, Budgets or Insights is a view choice only.
// The Android home-screen widgets and the budget alerts must keep describing
// the real current month, whatever month the app is showing.

import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/main.dart';
import 'package:stax/services/home_widget_service_io.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('home_widget');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late AppDatabase db;
  late int foodId;
  late Map<String, Object?> pushed;

  Future<void> spend(int paise, DateTime at) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: at,
    ),
  );

  setUp(() async {
    appNow = () => DateTime(2026, 11, 15, 10);
    SharedPreferences.setMockInitialValues({});
    db = openTestDatabase(seed: true);
    foodId = (await db.categoryRepository.getAll()).first.id;
    pushed = {};
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      if (call.method == 'saveWidgetData') {
        pushed[args!['id']! as String] = args['data'];
      }
      return true;
    });

    // October was a different month in every way a widget could show:
    // more spend, and a budget that its spend blew through.
    await db.budgetRepository.setForMonth(
      categoryId: null,
      year: 2026,
      month: 10,
      amountPaise: 1000000,
    );
    await spend(1500000, DateTime(2026, 10, 12));
    // November: a new cap and 85% of it spent, so a budget alert is due.
    await db.budgetRepository.setForMonth(
      categoryId: null,
      year: 2026,
      month: 11,
      amountPaise: 2000000,
    );
    await spend(1700000, DateTime(2026, 11, 3));
  });

  tearDown(() async {
    appNow = DateTime.now;
    messenger.setMockMethodCallHandler(channel, null);
    await db.close();
  });

  test('no widget or sync code reads the browsed month', () {
    final offenders = <String>[
      for (final entity in Directory('lib/services').listSync(recursive: true))
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            entity.readAsStringSync().contains('selectedMonthProvider'))
          entity.path,
    ];
    expect(offenders, isEmpty);

    // main.dart wires the sync and the alerts: it may only touch the browsed
    // month through the UI, never in the sync / alert paths.
    final main = File('lib/main.dart').readAsStringSync();
    expect(main.contains('selectedMonthProvider'), isFalse);
    expect(main, contains('currentMonthProvider'));

    final service = File('lib/services/home_widget_service_io.dart');
    expect(service.readAsStringSync(), contains('currentMonthKey()'));
  });

  test('a push describes this month even with a past month selected', () async {
    final c = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(c.dispose);
    c.listen(earliestMonthProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c.read(selectedMonthProvider.notifier).select((year: 2026, month: 10));
    expect(c.read(selectedMonthProvider), (year: 2026, month: 10));

    await const HomeWidgetService().sync(
      transactionRepository: c.read(transactionRepositoryProvider),
      budgetRepository: c.read(budgetRepositoryProvider),
    );

    expect(pushed['widget_month'], widgetMonthStamp((year: 2026, month: 11)));
    expect(pushed['widget_month_label'], 'November');
    expect(pushed['spent_this_month_text'], '₹17,000');
    expect(pushed['budget_total_text'], '₹20,000');
    expect(pushed['over_budget'], isFalse);
  });

  group('the running app', () {
    Future<ProviderContainer> pumpApp(WidgetTester tester) async {
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(onboardingComplete: Value(true)),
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      return ProviderScope.containerOf(tester.element(find.byType(StaxApp)));
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a resume while browsing October still pushes November', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await settle(tester);
      c.read(selectedMonthProvider.notifier).select((year: 2026, month: 10));
      await tester.pump();
      expect(c.read(selectedMonthProvider), (year: 2026, month: 10));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      // The sync scheduler waits out its debounce, then reads the database.
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);

      expect(pushed['widget_month'], '2026-11');
      expect(pushed['widget_month_label'], 'November');
      expect(pushed['spent_this_month_text'], '₹17,000');
      expect(pushed['left_text'], '₹3,000 left');
      // Still browsing October: the push did not move the view.
      expect(c.read(selectedMonthProvider), (year: 2026, month: 10));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('budget alerts on resume are keyed to the current month', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await settle(tester);
      c.read(selectedMonthProvider.notifier).select((year: 2026, month: 10));
      await tester.pump();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await settle(tester);

      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith('budget_alert_'));
      expect(keys.where((k) => k.endsWith('_2026-11')), isNotEmpty);
      expect(keys.where((k) => k.endsWith('_2026-10')), isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
