import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late Map<String, int> ids;

  setUp(() async {
    db = openTestDatabase(seed: true);
    ids = {for (final c in await db.categoryRepository.getAll()) c.name: c.id};
  });

  tearDown(() => db.close());

  Future<void> use(
    String category,
    int times, {
    TransactionType type = TransactionType.expense,
    int daysAgo = 2,
  }) async {
    for (var i = 0; i < times; i++) {
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 10000,
          type: type,
          categoryId: ids[category]!,
          occurredAt: DateTime.now().subtract(Duration(days: daysAgo)),
        ),
      );
    }
  }

  /// Transport x3, Food x2, Bills x1 in the window, so the row reads
  /// Transport, Food & Dining, Bills.
  Future<void> seedHistory() async {
    await use('Transport', 3);
    await use('Food & Dining', 2);
    await use('Bills', 1);
  }

  Future<void> pumpAdd(WidgetTester tester, {Transaction? editing}) async {
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AddScreen(editing: editing),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Finder chip(String category) =>
      find.byKey(ValueKey('add-frequent-chip-${ids[category]}'));

  Finder checkOn(String category) =>
      find.descendant(of: chip(category), matching: find.byIcon(Icons.check));

  Finder categoryField() => find.byKey(const ValueKey('add-category-field'));

  testWidgets('shows nothing without history', (tester) async {
    await pumpAdd(tester);

    expect(find.text('Frequent'), findsNothing);
    expect(find.byKey(const ValueKey('add-category-field')), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('offers the three most used, with 48dp targets and labels', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await use('Shopping', 1);
    await seedHistory();
    await pumpAdd(tester);

    expect(find.text('Frequent'), findsOneWidget);
    expect(chip('Transport'), findsOneWidget);
    expect(chip('Food & Dining'), findsOneWidget);
    expect(chip('Bills'), findsOneWidget);
    expect(chip('Shopping'), findsNothing);
    // Reading order: a later chip sits lower, or on the same line to the right.
    bool before(String a, String b) {
      final pa = tester.getTopLeft(chip(a));
      final pb = tester.getTopLeft(chip(b));
      return pa.dy < pb.dy || (pa.dy == pb.dy && pa.dx < pb.dx);
    }

    expect(before('Transport', 'Food & Dining'), isTrue);
    expect(before('Food & Dining', 'Bills'), isTrue);
    for (final name in ['Transport', 'Food & Dining', 'Bills']) {
      expect(tester.getSize(chip(name)).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('Frequent category, $name'), findsOneWidget);
    }

    semantics.dispose();
    await drainPendingTimers(tester);
  });

  testWidgets('tapping a chip selects that category in the dropdown', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    expect(
      find.descendant(of: categoryField(), matching: find.text('Transport')),
      findsNothing,
    );

    await tester.tap(chip('Transport'));
    await tester.pump();

    expect(
      find.descendant(of: categoryField(), matching: find.text('Transport')),
      findsOneWidget,
    );
    expect(checkOn('Transport'), findsOneWidget);
    expect(checkOn('Food & Dining'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('the chosen chip is the category that gets saved', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    await tester.enterText(find.byType(TextField).first, '120');
    await tester.tap(chip('Bills'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final saved = (await db.transactionRepository.getAll()).first;
    expect(saved.amountPaise, 12000);
    expect(saved.categoryId, ids['Bills']);

    await drainPendingTimers(tester);
  });

  testWidgets('a chip follows a category picked in the dropdown', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    await tester.tap(categoryField());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(MenuItemButton, 'Bills'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(checkOn('Bills'), findsOneWidget);
    expect(checkOn('Transport'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('Save and add another keeps the pick in sync', (tester) async {
    await seedHistory();
    await pumpAdd(tester);

    await tester.enterText(find.byType(TextField).first, '75');
    await tester.tap(chip('Food & Dining'));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('add-save-and-add-another-btn')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(await db.transactionRepository.getAll(), hasLength(7));
    expect(checkOn('Food & Dining'), findsOneWidget);
    expect(
      find.descendant(
        of: categoryField(),
        matching: find.text('Food & Dining'),
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).first, '80');
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final all = await db.transactionRepository.getAll();
    expect(
      all.where((t) => t.amountPaise == 7500 || t.amountPaise == 8000),
      hasLength(2),
    );
    for (final t in all.where(
      (t) => t.amountPaise == 7500 || t.amountPaise == 8000,
    )) {
      expect(t.categoryId, ids['Food & Dining']);
    }

    await drainPendingTimers(tester);
  });

  testWidgets('Income shows income categories only', (tester) async {
    await seedHistory();
    await use('Income', 2, type: TransactionType.income);
    await use('Other', 1, type: TransactionType.income);
    await pumpAdd(tester);

    expect(chip('Transport'), findsOneWidget);
    expect(chip('Income'), findsNothing);

    await tester.tap(find.text('Income'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(chip('Income'), findsOneWidget);
    expect(chip('Other'), findsOneWidget);
    expect(chip('Transport'), findsNothing);
    expect(chip('Food & Dining'), findsNothing);

    await tester.tap(chip('Other'));
    await tester.pump();
    expect(
      find.descendant(of: categoryField(), matching: find.text('Other')),
      findsOneWidget,
    );

    await drainPendingTimers(tester);
  });

  testWidgets('is not offered when editing an existing entry', (tester) async {
    await seedHistory();
    final tx = (await db.transactionRepository.getAll()).first;
    await pumpAdd(tester, editing: tx);

    expect(find.text('Frequent'), findsNothing);
    expect(chip('Transport'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('ignores charges older than 30 days', (tester) async {
    await use('Transport', 4, daysAgo: 45);
    await use('Bills', 1, daysAgo: 3);
    await pumpAdd(tester);

    expect(chip('Bills'), findsOneWidget);
    expect(chip('Transport'), findsNothing);

    await drainPendingTimers(tester);
  });
}
