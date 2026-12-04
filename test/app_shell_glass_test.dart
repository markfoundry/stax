import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/main.dart';
import 'package:stax/state/database_providers.dart';

import 'test_utils.dart';

/// The glass pill only works if tab content runs UNDER it and still scrolls
/// clear of it at the end. Driven through the real shell on a short screen so
/// every tab overflows.
void main() {
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase(seed: true);
    addTearDown(db.close);
  });

  Future<void> pumpShell(WidgetTester tester, {bool withData = true}) async {
    tester.view.physicalSize = const Size(360 * 3, 440 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await db.settingsRepository.updateSettings(
      const SettingsCompanion(onboardingComplete: Value(true)),
    );
    if (withData) {
      final categories = await db.categoryRepository.getAll();
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 25000,
          type: TransactionType.expense,
          categoryId: categories.first.id,
          occurredAt: DateTime.now(),
        ),
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const StaxApp(),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  }

  // Drift's watch streams never settle, so the tree is torn down before the
  // test ends to drain their cleanup timers.
  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  const tabs = {
    'Home': 'nav-item-home',
    'Activity': 'nav-item-transactions',
    'Insights': 'nav-item-stats',
    'Budgets': 'nav-item-budget',
  };

  for (final tab in tabs.entries) {
    testWidgets('${tab.key}: runs under the pill and ends clear of it', (
      tester,
    ) async {
      await pumpShell(tester);
      await openTab(tester, tab.value);

      final pill = tester.getRect(find.byKey(const ValueKey('nav-pill')));
      final scrollable = find
          .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
          .first;

      // The scroll view reaches the screen bottom, so rows pass behind the
      // glass instead of stopping above a bar.
      final viewport = find.descendant(
        of: scrollable,
        matching: find.byType(Viewport),
      );
      expect(tester.getRect(viewport.first).bottom, 440);
      expect(tester.getRect(viewport.first).bottom, greaterThan(pill.top));

      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(0), reason: 'must overflow');
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();

      // ...and at the end the last row stops above the pill.
      final list = tester.renderObject<RenderSliverList>(
        find
            .descendant(of: scrollable, matching: find.byType(SliverList))
            .first,
      );
      final last = list.lastChild!;
      final lastBottom = last.localToGlobal(Offset(0, last.size.height)).dy;
      expect(lastBottom, lessThanOrEqualTo(pill.top));

      await disposeApp(tester);
    });
  }

  testWidgets('Insights with no data centres its message above the pill', (
    tester,
  ) async {
    await pumpShell(tester, withData: false);
    await openTab(tester, 'nav-item-stats');

    final pill = tester.getRect(find.byKey(const ValueKey('nav-pill')));
    final message = find.text('Not enough data yet');
    expect(message, findsOneWidget);
    expect(tester.getRect(message).bottom, lessThanOrEqualTo(pill.top));

    await disposeApp(tester);
  });
}
