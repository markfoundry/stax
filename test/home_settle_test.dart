import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/settle_signal.dart';
import 'package:stax/ui/screens/home/home_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/formatters.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late SettleSignal settle;

  Future<void> spend(int paise) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: DateTime(DateTime.now().year, DateTime.now().month, 1, 0, 2),
    ),
  );

  setUp(() async {
    db = openTestDatabase();
    settle = SettleSignal();
    foodId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Food',
        color: '#FF7043',
        icon: 'restaurant',
        kind: CategoryKind.expense,
      ),
    );
    final now = DateTime.now();
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 6000000,
        periodStart: DateTime(now.year, now.month),
      ),
    );
    await spend(1000000);
  });

  tearDown(() async {
    settle.dispose();
    await db.close();
  });

  Future<void> pumpHome(WidgetTester tester, {bool reduce = false}) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: child!,
          ),
          home: HomeScreen(settle: settle),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// Hold, save an expense behind the "Add route", then release.
  Future<void> saveBehindAdd(WidgetTester tester, {bool play = true}) async {
    settle.hold();
    await tester.pump();
    await spend(500000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Held: Home still shows the old month while Add is up.
    expect(find.text(formatRupees(5000000)), findsOneWidget);
    settle.release(settle: play);
    await tester.pump();
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('a save rolls Left to spend from the old to the new total', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text(formatRupees(5000000)), findsOneWidget);

    await saveBehindAdd(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(formatRupees(4500000)), findsNothing);
    expect(find.text(formatRupees(5000000)), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text(formatRupees(4500000)), findsOneWidget);

    // One-shot: nothing keeps ticking.
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
    await drain(tester);
  });

  testWidgets('reduced motion shows the new total in one pump', (tester) async {
    await pumpHome(tester, reduce: true);
    await saveBehindAdd(tester);
    expect(find.text(formatRupees(4500000)), findsOneWidget);
    await drain(tester);
  });

  testWidgets('a release without a save jumps to the new values', (
    tester,
  ) async {
    await pumpHome(tester);
    await saveBehindAdd(tester, play: false);
    expect(find.text(formatRupees(4500000)), findsOneWidget);
    await drain(tester);
  });

  testWidgets('a tap during the settle jumps to the end', (tester) async {
    await pumpHome(tester);
    await saveBehindAdd(tester);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(tester.getCenter(find.text('Left to spend')));
    await tester.pump();
    expect(find.text(formatRupees(4500000)), findsOneWidget);
    await drain(tester);
  });
}
