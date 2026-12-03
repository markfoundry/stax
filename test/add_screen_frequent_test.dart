import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/add/category_chip_row.dart';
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

  Finder selectedChip(String category) =>
      find.byKey(ValueKey('add-selected-chip-${ids[category]}'));

  Finder moreChip() => find.byKey(const ValueKey('add-category-more-chip'));

  /// The row scrolls sideways and a phone shows about two chips, so reach a
  /// chip the way a user would.
  Future<void> tapChip(WidgetTester tester, Finder chip) async {
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pump();
  }

  /// Chips left to right as they read.
  List<String> chipOrder(WidgetTester tester) {
    final names = [
      for (final name in ids.keys)
        if (chip(name).evaluate().isNotEmpty ||
            selectedChip(name).evaluate().isNotEmpty)
          name,
    ];
    double left(String name) => tester
        .getTopLeft(
          chip(name).evaluate().isNotEmpty ? chip(name) : selectedChip(name),
        )
        .dx;
    return names..sort((a, b) => left(a).compareTo(left(b)));
  }

  testWidgets('without history the row is the first category and More', (
    tester,
  ) async {
    await pumpAdd(tester);

    expect(find.text('Frequent'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Frequent category')), findsNothing);
    expect(selectedChip('Food & Dining'), findsOneWidget);
    expect(
      checkOn('Food & Dining'),
      findsNothing,
    ); // selected chips are keyed apart
    expect(
      find.descendant(
        of: selectedChip('Food & Dining'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(moreChip(), findsOneWidget);
    expect(find.byKey(const ValueKey('add-category-field')), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('offers the three most used, with 48dp targets and labels', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await use('Shopping', 1);
    await seedHistory();
    await pumpAdd(tester);

    expect(find.text('Frequent'), findsNothing);
    expect(chip('Transport'), findsOneWidget);
    expect(chip('Food & Dining'), findsOneWidget);
    expect(chip('Bills'), findsOneWidget);
    expect(chip('Shopping'), findsNothing);
    expect(selectedChip('Shopping'), findsNothing);

    // The chosen category (the newest entry's, Bills) leads, the rest keep
    // their rank, and each appears once.
    expect(checkOn('Bills'), findsOneWidget);
    expect(chipOrder(tester), ['Bills', 'Transport', 'Food & Dining']);
    expect(
      find.descendant(
        of: find.byType(CategoryChipRow),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );

    for (final name in ['Bills', 'Transport', 'Food & Dining']) {
      await tester.ensureVisible(chip(name));
      await tester.pump();
      expect(tester.getSize(chip(name)).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('Frequent category, $name'), findsOneWidget);
    }
    expect(tester.getSize(moreChip()).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('All categories'), findsOneWidget);

    semantics.dispose();
    await drainPendingTimers(tester);
  });

  testWidgets('tapping a chip selects it and moves it to the front', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    expect(checkOn('Transport'), findsNothing);
    expect(chipOrder(tester).first, 'Bills');

    await tapChip(tester, chip('Transport'));

    expect(checkOn('Transport'), findsOneWidget);
    expect(checkOn('Bills'), findsNothing);
    expect(chipOrder(tester), ['Transport', 'Food & Dining', 'Bills']);

    await drainPendingTimers(tester);
  });

  testWidgets('the chosen chip is the category that gets saved', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '120',
    );
    await tapChip(tester, chip('Food & Dining'));
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final saved = (await db.transactionRepository.getAll()).first;
    expect(saved.amountPaise, 12000);
    expect(saved.categoryId, ids['Food & Dining']);

    await drainPendingTimers(tester);
  });

  Finder sheetGrid() => find.byKey(const ValueKey('add-category-sheet-grid'));
  Finder sheetItem(String name) =>
      find.descendant(of: sheetGrid(), matching: find.text(name));

  testWidgets('a pick from All scrolls the row back so the choice is in view', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    final scrollable = find.descendant(
      of: find.byType(CategoryChipRow),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scrollable, const Offset(-400, 0));
    await tester.pump();
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );

    await tester.tap(moreChip());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(sheetItem('Shopping'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
    expect(selectedChip('Shopping').hitTestable(), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('All opens every category and a pick becomes the chosen chip', (
    tester,
  ) async {
    await seedHistory();
    await pumpAdd(tester);

    await tester.tap(moreChip());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    for (final name in ['Shopping', 'Bills', 'Transport', 'Food & Dining']) {
      expect(sheetItem(name), findsOneWidget, reason: name);
    }
    // A sheet, not an overlay: every tile sits inside the screen.
    final tile = tester.getRect(sheetItem('Shopping'));
    expect(tile.left, greaterThanOrEqualTo(0));
    expect(tile.right, lessThanOrEqualTo(360));
    // The chosen category is ticked in the sheet.
    expect(
      find.descendant(of: sheetGrid(), matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );

    await tester.tap(sheetItem('Shopping'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(sheetGrid(), findsNothing);

    expect(selectedChip('Shopping'), findsOneWidget);
    expect(
      find.descendant(
        of: selectedChip('Shopping'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(checkOn('Bills'), findsNothing);
    expect(chipOrder(tester).first, 'Shopping');

    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '10',
    );
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      (await db.transactionRepository.getAll()).first.categoryId,
      ids['Shopping'],
    );

    await drainPendingTimers(tester);
  });

  testWidgets('Save and add another keeps the pick', (tester) async {
    await seedHistory();
    await pumpAdd(tester);

    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '75',
    );
    await tapChip(tester, chip('Food & Dining'));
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
    expect(chipOrder(tester).first, 'Food & Dining');

    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '80',
    );
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final all = await db.transactionRepository.getAll();
    final added = all.where(
      (t) => t.amountPaise == 7500 || t.amountPaise == 8000,
    );
    expect(added, hasLength(2));
    for (final t in added) {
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
    // Other is the newest income entry's, so it is the one chosen.
    expect(checkOn('Other'), findsOneWidget);

    await tapChip(tester, chip('Income'));
    expect(checkOn('Income'), findsOneWidget);
    expect(checkOn('Other'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'editing shows the entry\'s category and More, no frequent chips',
    (tester) async {
      await seedHistory();
      final tx = (await db.transactionRepository.getAll()).first;
      await pumpAdd(tester, editing: tx);

      expect(chip('Transport'), findsNothing);
      expect(chip('Food & Dining'), findsNothing);
      expect(
        find.byKey(ValueKey('add-selected-chip-${tx.categoryId}')),
        findsOneWidget,
      );
      expect(moreChip(), findsOneWidget);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('ignores charges older than 30 days', (tester) async {
    await use('Transport', 4, daysAgo: 45);
    await use('Bills', 1, daysAgo: 3);
    await pumpAdd(tester);

    expect(chip('Bills'), findsOneWidget);
    expect(chip('Transport'), findsNothing);
    expect(selectedChip('Transport'), findsNothing);

    await drainPendingTimers(tester);
  });
}
