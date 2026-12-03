// Dedicated widget test for TransactionsScreen (see widget_test.dart's
// header comment on why this can't be exercised through the full app shell -
// IndexedStack only ever treats the selected tab as "onstage").

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/transaction_repository.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/transactions/transactions_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

class _FailingDeleteRepo extends TransactionRepository {
  _FailingDeleteRepo(super.db);

  @override
  Future<int> deleteTransaction(int id) async => throw StateError('disk full');
}

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  /// TransactionsScreen's ListView is taller than the default 800x600 test
  /// surface, which would otherwise leave rows un-built (sliver
  /// virtualization) - see widget_test.dart for the same fix applied to Home.
  Future<void> pumpTransactionsScreen(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), ...overrides],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const TransactionsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Drift's watch() streams stay open indefinitely, so pumpAndSettle right
  /// after pumpWidget would hang forever - but it's safe (and required, per
  /// widget_test.dart) once the tree is torn down at the end of a test, to
  /// drain the one-shot cleanup timers each subscription schedules on cancel.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<int> foodCategoryId() async {
    final categories = await db.categoryRepository.getAll();
    return categories.firstWhere((c) => c.name == 'Food & Dining').id;
  }

  Future<int> addTx(
    int categoryId,
    String payee, {
    int amountPaise = 12000,
    DateTime? at,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: amountPaise,
      type: TransactionType.expense,
      categoryId: categoryId,
      payee: Value(payee),
      occurredAt: at ?? DateTime(2026, 7, 5),
    ),
  );

  /// Lets queued database work, stream emissions and animations land.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Swipes the row titled [text] away and waits for the delete to land.
  Future<void> swipeDelete(WidgetTester tester, String text) async {
    await tester.drag(find.text(text), const Offset(-500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
  }

  testWidgets('shows the "Nothing here yet" empty state with no transactions', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);

    await pumpTransactionsScreen(tester);

    expect(find.text('Nothing here yet'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('tapping a transaction row opens it in the edit screen', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 12000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Cafe'),
        occurredAt: DateTime(2026, 7, 5),
      ),
    );

    await pumpTransactionsScreen(tester);

    expect(find.text('Cafe'), findsOneWidget);
    await tester.tap(find.text('Cafe'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('shows a chip for each tag attached to a transaction', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    final workId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    final travelId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Travel', color: '#AB47BC'),
    );
    final txId = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 12000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Cafe'),
        occurredAt: DateTime(2026, 7, 5),
      ),
    );
    await db.tagRepository.setTagsForTransaction(txId, [workId, travelId]);

    await pumpTransactionsScreen(tester);

    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Travel'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('a transaction with no tags shows no tag chips', (tester) async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 12000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Cafe'),
        occurredAt: DateTime(2026, 7, 5),
      ),
    );

    await pumpTransactionsScreen(tester);

    expect(find.text('Work'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('swipe-to-delete removes the row at once, with no dialog', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final txId = await addTx(foodId, 'Cafe');

    final haptics = recordHaptics(tester);
    await pumpTransactionsScreen(tester);
    await swipeDelete(tester, 'Cafe');

    // A tick when the swipe reaches the action, a firmer one once deleted.
    expect(haptics, containsAllInOrder(['lightImpact', 'mediumImpact']));
    expect(find.text('Delete this entry?'), findsNothing);
    expect(await db.transactionRepository.getById(txId), isNull);
    expect(find.text('Cafe'), findsNothing);
    expect(find.text('Deleted Cafe'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Undo restores the same row, tags included', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final workId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    final txId = await addTx(foodId, 'Cafe');
    await db.tagRepository.setTagsForTransaction(txId, [workId]);
    final original = (await db.transactionRepository.getById(txId))!;

    await pumpTransactionsScreen(tester);
    await swipeDelete(tester, 'Cafe');
    expect(find.text('Cafe'), findsNothing);
    expect(find.text('Work'), findsNothing);

    final haptics = recordHaptics(tester);
    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(haptics, contains('successNotification'));
    expect(await db.transactionRepository.getById(txId), original);
    expect((await db.tagRepository.tagsForTransaction(txId)).single.id, workId);
    expect(find.text('Cafe'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Undo still works after the list changed', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final cafeId = await addTx(foodId, 'Cafe');
    await addTx(foodId, 'Bakery', at: DateTime(2026, 7, 4));

    await pumpTransactionsScreen(tester);
    await swipeDelete(tester, 'Cafe');

    // Meanwhile a newer row lands and an older one goes away.
    await addTx(foodId, 'Taxi', at: DateTime(2026, 7, 9));
    await db.transactionRepository.deleteTransaction(
      (await db.transactionRepository.getAll())
          .firstWhere((t) => t.payee == 'Bakery')
          .id,
    );
    await settle(tester);

    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(find.text('Cafe'), findsOneWidget);
    expect(find.text('Taxi'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);
    expect((await db.transactionRepository.getById(cafeId))!.payee, 'Cafe');

    await drainPendingTimers(tester);
  });

  testWidgets('a second quick delete replaces the first Undo; the first stays '
      'deleted', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final aId = await addTx(foodId, 'Alpha', at: DateTime(2026, 7, 5, 12));
    final bId = await addTx(foodId, 'Bravo', at: DateTime(2026, 7, 5, 11));

    await pumpTransactionsScreen(tester);
    await swipeDelete(tester, 'Alpha');
    await swipeDelete(tester, 'Bravo');

    expect(find.text('Deleted Alpha'), findsNothing);
    expect(find.text('Deleted Bravo'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(await db.transactionRepository.getById(bId), isNotNull);
    expect(await db.transactionRepository.getById(aId), isNull);
    expect(find.text('Bravo'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('the snackbar times out after 5s and the delete stays', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final txId = await addTx(foodId, 'Cafe');

    await pumpTransactionsScreen(tester);
    await swipeDelete(tester, 'Cafe');
    expect(find.text('Undo'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Undo'), findsNothing);
    expect(await db.transactionRepository.getById(txId), isNull);

    await drainPendingTimers(tester);
  });

  testWidgets('with a screen reader on, the Undo snackbar stays until acted '
      'on', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final txId = await addTx(foodId, 'Cafe');

    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
            child: child!,
          ),
          home: const TransactionsScreen(),
        ),
      ),
    );
    await settle(tester);
    await swipeDelete(tester, 'Cafe');

    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await db.transactionRepository.getById(txId), isNotNull);

    await drainPendingTimers(tester);
  });

  testWidgets('the row offers Delete as a screen reader action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final txId = await addTx(foodId, 'Cafe');

    await pumpTransactionsScreen(tester);

    final row = find.byKey(ValueKey('txn-row-$txId'));
    final data = tester.getSemantics(row).getSemanticsData();
    final actions = data.customSemanticsActionIds!
        .map(CustomSemanticsAction.getAction)
        .map((a) => a!.label)
        .toList();
    expect(actions, ['Delete']);

    final node = tester.getSemantics(row);
    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Delete'),
      ),
    );
    await settle(tester);

    expect(await db.transactionRepository.getById(txId), isNull);
    expect(find.text('Cafe'), findsNothing);
    expect(find.text('Undo'), findsOneWidget);

    handle.dispose();
    await drainPendingTimers(tester);
  });

  testWidgets('Undo works after the screen itself is gone', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final txId = await addTx(foodId, 'Cafe');
    final showScreen = ValueNotifier(true);
    addTearDown(showScreen.dispose);

    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: ValueListenableBuilder<bool>(
            valueListenable: showScreen,
            builder: (_, show, _) => show
                ? const TransactionsScreen()
                : const Scaffold(body: Text('elsewhere')),
          ),
        ),
      ),
    );
    await settle(tester);

    await swipeDelete(tester, 'Cafe');
    showScreen.value = false;
    await settle(tester);
    expect(find.text('elsewhere'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(await db.transactionRepository.getById(txId), isNotNull);

    await drainPendingTimers(tester);
  });

  testWidgets('a restore that is refused says so', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final txId = await addTx(foodId, 'Cafe');

    await pumpTransactionsScreen(tester);
    await swipeDelete(tester, 'Cafe');
    // The id gets taken again (e.g. a backup restore) before Undo.
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        id: Value(txId),
        amountPaise: 1,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: DateTime(2026, 7, 6),
      ),
    );
    await settle(tester);

    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(find.text('Could not restore that entry'), findsOneWidget);
    expect((await db.transactionRepository.getById(txId))!.amountPaise, 1);

    await drainPendingTimers(tester);
  });

  testWidgets('the app bar says Activity, matching the tab', (tester) async {
    db = openTestDatabase(seed: true);
    await pumpTransactionsScreen(tester);

    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Transactions'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('a day shares one card, with its net on the header and rows '
      'sized for a thumb', (tester) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    final workId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5, 12));
    final tagged = await addTx(foodId, 'Lunch', at: DateTime(2026, 7, 5, 11));
    await db.tagRepository.setTagsForTransaction(tagged, [workId]);
    await addTx(foodId, 'Taxi', at: DateTime(2026, 7, 4));

    await pumpTransactionsScreen(tester);

    // Two headers (one per day), not one per row.
    expect(find.text('Sun, 5 July'), findsOneWidget);
    expect(find.text('Sat, 4 July'), findsOneWidget);
    expect(find.text('−₹240'), findsOneWidget); // the 5th: 2 x 120
    // Cafe and Lunch sit in the same card; Taxi is in another.
    expect(
      find.ancestor(of: find.text('Cafe'), matching: find.byType(Divider)),
      findsNothing,
    );
    final cafeCard = find
        .ancestor(of: find.text('Cafe'), matching: find.byType(Container))
        .evaluate()
        .where((e) => (e.widget as Container).clipBehavior == Clip.antiAlias)
        .single;
    expect(
      find.descendant(
        of: find.byElementPredicate((e) => e == cafeCard),
        matching: find.text('Lunch'),
      ),
      findsOneWidget,
    );

    for (final id in [1, tagged, 3]) {
      final size = tester.getSize(find.byKey(ValueKey('txn-row-$id')));
      expect(size.height, greaterThanOrEqualTo(48), reason: 'row $id');
      expect(size.height, lessThanOrEqualTo(72), reason: 'row $id');
    }
    // A plain row is the compact 56dp; a tagged one only a little taller.
    expect(tester.getSize(find.byKey(const ValueKey('txn-row-1'))).height, 56);

    await drainPendingTimers(tester);
  });

  testWidgets('the summary says what it covers and adds up the listed rows', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final foodId = await foodCategoryId();
    await addTx(foodId, 'Cafe');
    await addTx(foodId, 'Bakery', amountPaise: 8000, at: DateTime(2026, 7, 4));

    await pumpTransactionsScreen(tester);

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('txn-summary-scope'))).data,
      'All time',
    );
    expect(find.text('₹200'), findsOneWidget); // 120 + 80

    await tester.enterText(find.byType(TextField), 'bak');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('txn-summary-scope'))).data,
      '1 filter',
    );
    expect(find.text('₹80'), findsOneWidget);
    expect(find.text('₹200'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('a failed swipe-to-delete brings the row back and says so', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    final txId = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 12000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Cafe'),
        occurredAt: DateTime(2026, 7, 5),
      ),
    );

    await pumpTransactionsScreen(
      tester,
      overrides: [
        transactionRepositoryProvider.overrideWithValue(_FailingDeleteRepo(db)),
      ],
    );

    await swipeDelete(tester, 'Cafe');

    expect(find.text('Could not delete that entry'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(find.text('Cafe'), findsOneWidget);
    expect(await db.transactionRepository.getById(txId), isNotNull);

    await drainPendingTimers(tester);
  });
}
