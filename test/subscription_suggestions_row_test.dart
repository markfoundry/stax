import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/subscription_providers.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = openTestDatabase();
    categoryId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Entertainment',
        color: '#FF7043',
        icon: 'movie',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() => db.close());

  Future<void> addMonthlyHistory(String payee, {int amount = 64900}) async {
    final now = DateTime.now();
    for (var back = 4; back >= 1; back--) {
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: amount,
          type: TransactionType.expense,
          categoryId: categoryId,
          payee: Value(payee),
          occurredAt: DateTime(now.year, now.month - back, 20, 9),
        ),
      );
    }
  }

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const HomeScreen()),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  final row = find.byKey(const ValueKey('home-subscription-row-btn'));
  final dismiss = find.byKey(
    const ValueKey('home-subscription-row-dismiss-btn'),
  );

  testWidgets('is absent when nothing looks like a subscription', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(row, findsNothing);
    expect(find.textContaining('possible subscription'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('counts the suggestions, singular and plural', (tester) async {
    await addMonthlyHistory('Netflix');
    await pumpHome(tester);

    expect(find.text('1 possible subscription'), findsOneWidget);

    await addMonthlyHistory('Spotify', amount: 11900);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text('2 possible subscriptions'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('is a button with a tap action for screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await addMonthlyHistory('Netflix');
    await pumpHome(tester);

    expect(
      tester.getSemantics(
        find.bySemanticsLabel(
          '1 possible subscription, review in recurring entries',
        ),
      ),
      matchesSemantics(
        label: '1 possible subscription, review in recurring entries',
        isButton: true,
        hasTapAction: true,
      ),
    );

    semantics.dispose();
    await drainPendingTimers(tester);
  });

  testWidgets('opens the suggestions on Recurring entries', (tester) async {
    await addMonthlyHistory('Netflix');
    await pumpHome(tester);

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text('Recurring entries'), findsOneWidget);
    expect(find.text('Suggested from your history'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('dismissing hides it and stores the time', (tester) async {
    await addMonthlyHistory('Netflix');
    await pumpHome(tester);
    expect(tester.getSize(dismiss).height, greaterThanOrEqualTo(48));

    await tester.tap(dismiss);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(row, findsNothing);
    final stored = await SharedPreferences.getInstance();
    expect(stored.getInt(SubscriptionPrefsNotifier.homeRowKey), isNotNull);

    await drainPendingTimers(tester);
  });

  testWidgets('stays hidden for 14 days, then comes back', (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      SubscriptionPrefsNotifier.homeRowKey: now
          .subtract(const Duration(days: 13))
          .millisecondsSinceEpoch,
    });
    SharedPreferences.resetStatic();
    await addMonthlyHistory('Netflix');
    await pumpHome(tester);
    expect(row, findsNothing);
    await drainPendingTimers(tester);

    SharedPreferences.setMockInitialValues({
      SubscriptionPrefsNotifier.homeRowKey: now
          .subtract(const Duration(days: 15))
          .millisecondsSinceEpoch,
    });
    SharedPreferences.resetStatic();
    await pumpHome(tester);

    expect(row, findsOneWidget);

    await drainPendingTimers(tester);
  });
}
