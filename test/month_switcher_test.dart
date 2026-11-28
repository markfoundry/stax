import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/month_switcher.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;

  const prev = ValueKey('month-switcher-prev');
  const next = ValueKey('month-switcher-next');
  const label = ValueKey('month-switcher-label');
  const thisMonth = ValueKey('month-switcher-this-month');

  setUp(() async {
    appNow = () => DateTime(2026, 11, 15, 10);
    db = openTestDatabase(seed: true);
    foodId = (await db.categoryRepository.getAll()).first.id;
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  /// A widget test that tears the tree down afterwards, so the drift stream's
  /// cleanup timer is not left pending.
  void testSwitcher(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });

  Future<void> spend(DateTime at) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 1000,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: at,
    ),
  );

  Future<ProviderContainer> pumpSwitcher(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: MonthSwitcher()),
        ),
      ),
    );
    await tester.pump();
    // The earliest-month read is real async drift work.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    return ProviderScope.containerOf(
      tester.element(find.byType(MonthSwitcher)),
    );
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool enabled(WidgetTester tester, Key key) =>
      tester
          .widget<IconButton>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed !=
      null;

  testSwitcher('starts on the current month with nothing after it', (
    tester,
  ) async {
    await spend(DateTime(2026, 8, 3));
    await pumpSwitcher(tester);

    expect(find.text('November'), findsOneWidget);
    expect(enabled(tester, next), isFalse);
    expect(enabled(tester, prev), isTrue);
    expect(find.byKey(thisMonth), findsNothing);
  });

  testSwitcher('prev and next page the month; This month jumps back', (
    tester,
  ) async {
    await spend(DateTime(2026, 8, 3));
    final c = await pumpSwitcher(tester);

    await tapAndSettle(tester, find.byKey(prev));
    expect(find.text('October'), findsOneWidget);
    expect(c.read(selectedMonthProvider), (year: 2026, month: 10));
    expect(find.byKey(thisMonth), findsOneWidget);
    expect(enabled(tester, next), isTrue);

    await tapAndSettle(tester, find.byKey(prev));
    expect(find.text('September'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(next));
    expect(find.text('October'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(prev));
    await tapAndSettle(tester, find.byKey(thisMonth));
    expect(find.text('November'), findsOneWidget);
    expect(c.read(selectedMonthProvider), (year: 2026, month: 11));
    expect(find.byKey(thisMonth), findsNothing);
  });

  testSwitcher('prev stops at the month of the earliest transaction', (
    tester,
  ) async {
    await spend(DateTime(2026, 9, 3));
    await pumpSwitcher(tester);

    await tapAndSettle(tester, find.byKey(prev));
    await tapAndSettle(tester, find.byKey(prev));
    expect(find.text('September'), findsOneWidget);
    expect(enabled(tester, prev), isFalse);

    await tapAndSettle(tester, find.byKey(prev));
    expect(find.text('September'), findsOneWidget);
  });

  testSwitcher('with no transactions there is nothing to page to', (
    tester,
  ) async {
    await pumpSwitcher(tester);

    expect(enabled(tester, prev), isFalse);
    expect(enabled(tester, next), isFalse);
    expect(find.byKey(thisMonth), findsNothing);
  });

  testSwitcher('another year shows the year in the label', (tester) async {
    await spend(DateTime(2025, 6, 3));
    final c = await pumpSwitcher(tester);

    c.read(selectedMonthProvider.notifier).select((year: 2025, month: 12));
    await tester.pump();

    expect(find.text('December 2025'), findsOneWidget);
  });

  testSwitcher('a rollover while browsing lands on the new current month', (
    tester,
  ) async {
    await spend(DateTime(2026, 8, 3));
    final c = await pumpSwitcher(tester);
    await tapAndSettle(tester, find.byKey(prev));
    expect(find.text('October'), findsOneWidget);

    appNow = () => DateTime(2026, 12, 1, 0, 0, 2);
    c.read(currentMonthProvider.notifier).syncToNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('December'), findsOneWidget);
    expect(find.byKey(thisMonth), findsNothing);
  });

  testSwitcher('controls are 48dp and speak what they do', (tester) async {
    final handle = tester.ensureSemantics();
    await spend(DateTime(2026, 8, 3));
    await pumpSwitcher(tester);
    await tapAndSettle(tester, find.byKey(prev));

    for (final key in [prev, next, label, thisMonth]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48), reason: '$key');
      expect(size.height, greaterThanOrEqualTo(48), reason: '$key');
    }
    expect(tester.getSemantics(find.byKey(prev)).label, 'Previous month');
    expect(tester.getSemantics(find.byKey(next)).label, 'Next month');
    final select = tester.getSemantics(find.byKey(label));
    expect(select.label, 'Select month');
    expect(select.value, 'October');
    expect(find.bySemanticsLabel('This month'), findsOneWidget);

    handle.dispose();
  });

  for (final scale in [1.3, 2.0]) {
    testSwitcher('a far-back month and This month fit a phone at ${scale}x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await spend(DateTime(2025, 3, 3));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const Scaffold(body: MonthSwitcher()),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      ProviderScope.containerOf(
        tester.element(find.byType(MonthSwitcher)),
      ).read(selectedMonthProvider.notifier).select((year: 2025, month: 9));
      await tester.pump();

      expect(find.byKey(thisMonth), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('month sheet', () {
    testSwitcher('opens from the label and picks a month', (tester) async {
      await spend(DateTime(2026, 3, 3));
      final c = await pumpSwitcher(tester);

      await tapAndSettle(tester, find.byKey(label));
      expect(find.text('Select month'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('month-sheet-2026-5')),
      );
      expect(c.read(selectedMonthProvider), (year: 2026, month: 5));
      expect(find.text('Select month'), findsNothing);
      expect(find.text('May'), findsOneWidget);
    });

    testSwitcher('months before the first transaction and after now are off', (
      tester,
    ) async {
      await spend(DateTime(2026, 3, 3));
      final c = await pumpSwitcher(tester);
      await tapAndSettle(tester, find.byKey(label));

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('month-sheet-2026-2')),
      );
      expect(c.read(selectedMonthProvider), (year: 2026, month: 11));
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('month-sheet-2026-12')),
      );
      expect(c.read(selectedMonthProvider), (year: 2026, month: 11));
      expect(find.text('Select month'), findsOneWidget, reason: 'still open');
    });

    testSwitcher('the year stepper only spans years that hold data', (
      tester,
    ) async {
      await spend(DateTime(2025, 9, 3));
      final c = await pumpSwitcher(tester);
      await tapAndSettle(tester, find.byKey(label));

      const prevYear = ValueKey('month-sheet-prev-year');
      const nextYear = ValueKey('month-sheet-next-year');
      expect(enabled(tester, nextYear), isFalse);
      expect(enabled(tester, prevYear), isTrue);

      await tapAndSettle(tester, find.byKey(prevYear));
      expect(find.text('2025'), findsOneWidget);
      expect(enabled(tester, prevYear), isFalse);
      expect(enabled(tester, nextYear), isTrue);

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('month-sheet-2025-10')),
      );
      expect(c.read(selectedMonthProvider), (year: 2025, month: 10));
      expect(find.text('October 2025'), findsOneWidget);
    });

    testSwitcher('cells speak month and year, and the picked one is selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await spend(DateTime(2026, 3, 3));
      await pumpSwitcher(tester);
      await tapAndSettle(tester, find.byKey(label));

      final november = tester.getSemantics(
        find.byKey(const ValueKey('month-sheet-2026-11')),
      );
      expect(november.label, 'November 2026');
      expect(november.flagsCollection.isSelected, ui.Tristate.isTrue);
      final size = tester.getSize(
        find.byKey(const ValueKey('month-sheet-2026-4')),
      );
      expect(size.height, greaterThanOrEqualTo(48));

      handle.dispose();
    });
  });
}
