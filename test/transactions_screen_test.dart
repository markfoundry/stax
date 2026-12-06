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
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/transactions/transactions_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/clock.dart';

import 'memory_receipt_store.dart';
import 'test_utils.dart';

class _FailingDeleteRepo extends TransactionRepository {
  _FailingDeleteRepo(super.db);

  @override
  Future<int> deleteTransaction(int id) async => throw StateError('disk full');
}

/// Undo's re-insert takes a while, as it can on a busy phone.
class _SlowRestoreRepo extends TransactionRepository {
  _SlowRestoreRepo(super.db);

  @override
  Future<bool> restoreDeleted(DeletedTransaction deleted) async {
    await Future<void>.delayed(const Duration(seconds: 3));
    return super.restoreDeleted(deleted);
  }
}

void main() {
  late AppDatabase db;

  // The list opens on the current month, so the clock stands in July 2026,
  // where the rows below are dated.
  setUp(() => appNow = () => DateTime(2026, 7, 20, 12));

  tearDown(() {
    appNow = DateTime.now;
    return db.close();
  });

  /// TransactionsScreen's ListView is taller than the default 800x600 test
  /// surface, which would otherwise leave rows un-built (sliver
  /// virtualization) - see widget_test.dart for the same fix applied to Home.
  Future<void> pumpTransactionsScreen(
    WidgetTester tester, {
    List<Override> overrides = const [],
    double textScale = 1,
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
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

  testWidgets('an entry kept outside the budget says so in its row', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final food = await foodCategoryId();
    final inside = await addTx(food, 'Cafe');
    final outside = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 500000,
        type: TransactionType.expense,
        categoryId: food,
        payee: const Value('Flight'),
        occurredAt: DateTime(2026, 7, 6),
        excludeFromBudget: const Value(true),
      ),
    );

    await pumpTransactionsScreen(tester);
    await settle(tester);

    Finder subtitleOf(int id) => find.descendant(
      of: find.byKey(ValueKey('txn-row-$id')),
      matching: find.textContaining('Food & Dining'),
    );
    expect(
      tester.widget<Text>(subtitleOf(outside)).data,
      contains('Outside budget'),
    );
    expect(
      tester.widget<Text>(subtitleOf(inside)).data,
      isNot(contains('Outside budget')),
    );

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

  group('receipt image of a deleted entry', () {
    late MemoryReceiptStore receipts;
    late String path;
    late int txId;

    Future<void> pumpWithReceipt(
      WidgetTester tester, {
      bool slowRestore = false,
    }) async {
      db = openTestDatabase(seed: true);
      receipts = MemoryReceiptStore();
      path = receipts.put('cafe.jpg');
      txId = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 12000,
          type: TransactionType.expense,
          categoryId: await foodCategoryId(),
          payee: const Value('Cafe'),
          occurredAt: DateTime(2026, 7, 5),
          receiptPath: Value(path),
        ),
      );
      await pumpTransactionsScreen(
        tester,
        overrides: [
          receiptStoreProvider.overrideWithValue(() async => receipts),
          if (slowRestore)
            transactionRepositoryProvider.overrideWithValue(
              _SlowRestoreRepo(db),
            ),
        ],
      );
    }

    testWidgets('stays while Undo is offered, goes when the delete is final', (
      tester,
    ) async {
      await pumpWithReceipt(tester);
      await swipeDelete(tester, 'Cafe');

      expect(find.text('Undo'), findsOneWidget);
      expect(receipts.files.keys, [path]);

      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.text('Undo'), findsNothing);
      expect(await db.transactionRepository.getById(txId), isNull);
      expect(receipts.files, isEmpty);

      await drainPendingTimers(tester);
    });

    testWidgets('Undo keeps the image, even when the restore lands after the '
        'snackbar has closed', (tester) async {
      await pumpWithReceipt(tester, slowRestore: true);
      await swipeDelete(tester, 'Cafe');

      await tester.tap(find.text('Undo'));
      // The snackbar is gone well before the slow restore finishes.
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Undo'), findsNothing);
      expect(await db.transactionRepository.getById(txId), isNull);
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);

      expect((await db.transactionRepository.getById(txId))!.receiptPath, path);
      expect(receipts.files.keys, [path]);

      await drainPendingTimers(tester);
    });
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
      'July',
    );
    expect(find.text('₹200'), findsOneWidget); // 120 + 80

    await tester.enterText(find.byType(TextField), 'bak');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('txn-summary-scope'))).data,
      'July · 1 filter',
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

  group('month scope', () {
    String scope(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('txn-summary-scope')))
        .data!;

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('opens on the current month, not everything', (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));
      await addTx(foodId, 'Bakery', at: DateTime(2026, 6, 20));

      await pumpTransactionsScreen(tester);

      expect(find.text('Cafe'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);
      expect(scope(tester), 'July');
      expect(find.text('₹120'), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('previous and next page the list by month', (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));
      await addTx(foodId, 'Bakery', at: DateTime(2026, 6, 20));

      await pumpTransactionsScreen(tester);
      await tap(tester, 'month-switcher-prev');

      expect(find.text('Bakery'), findsOneWidget);
      expect(find.text('Cafe'), findsNothing);
      expect(scope(tester), 'June');

      await tap(tester, 'month-switcher-next');
      expect(find.text('Cafe'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('All time lists every month and toggles back', (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));
      await addTx(foodId, 'Bakery', at: DateTime(2026, 6, 20));

      await pumpTransactionsScreen(tester);
      await tap(tester, 'txn-all-time-chip');

      expect(find.text('Cafe'), findsOneWidget);
      expect(find.text('Bakery'), findsOneWidget);
      expect(scope(tester), 'All time');
      expect(find.text('₹240'), findsOneWidget);

      await tap(tester, 'txn-all-time-chip');
      expect(find.text('Bakery'), findsNothing);
      expect(scope(tester), 'July');

      await drainPendingTimers(tester);
    });

    testWidgets('an empty month says so, not "no match"', (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Bakery', at: DateTime(2026, 6, 20));

      await pumpTransactionsScreen(tester);

      expect(find.text('Nothing in July'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('search stays inside the month shown', (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));
      await addTx(foodId, 'Bakery', at: DateTime(2026, 6, 20));

      await pumpTransactionsScreen(tester);
      await tester.enterText(find.byType(TextField), 'bak');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Bakery'), findsNothing);
      expect(find.text('No transactions match your search'), findsOneWidget);

      await tap(tester, 'txn-all-time-chip');
      expect(find.text('Bakery'), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('the month controls sit at the left edge, labels centred in '
        'their pills', (tester) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));

      await pumpTransactionsScreen(tester);

      expect(
        tester.getTopLeft(find.byKey(const ValueKey('month-switcher-prev'))).dx,
        lessThan(16),
      );
      for (final key in ['txn-all-time-chip', 'txn-type-chip-expense']) {
        final pill = find.byKey(ValueKey(key));
        final label = find.descendant(of: pill, matching: find.byType(Text));
        expect(
          (tester.getCenter(label).dy - tester.getCenter(pill).dy).abs(),
          lessThan(1),
          reason: key,
        );
      }

      await drainPendingTimers(tester);
    });

    testWidgets('the filter chips and month controls fit at 1.3x and 2x text', (
      tester,
    ) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));
      await addTx(foodId, 'Bakery', at: DateTime(2026, 6, 20));

      for (final scale in [1.3, 2.0]) {
        await pumpTransactionsScreen(tester, textScale: scale);
        await tap(tester, 'month-switcher-prev');
        expect(tester.takeException(), isNull, reason: 'scale $scale');
        expect(find.byKey(const ValueKey('txn-all-time-chip')), findsOneWidget);
        await drainPendingTimers(tester);
      }
    });

    testWidgets('the type chips narrow the month and are 48dp targets', (
      tester,
    ) async {
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 500000,
          type: TransactionType.income,
          categoryId: foodId,
          payee: const Value('Salary'),
          occurredAt: DateTime(2026, 7, 1),
        ),
      );

      await pumpTransactionsScreen(tester);
      expect(find.text('Salary'), findsOneWidget);

      await tap(tester, 'txn-type-chip-expense');
      expect(find.text('Cafe'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
      expect(scope(tester), 'July · 1 filter');
      expect(
        tester
            .getSize(find.byKey(const ValueKey('txn-type-chip-expense')))
            .height,
        greaterThanOrEqualTo(48),
      );

      await drainPendingTimers(tester);
    });

    testWidgets('chips and controls are 48dp tall and labeled', (tester) async {
      final handle = tester.ensureSemantics();
      db = openTestDatabase(seed: true);
      final foodId = await foodCategoryId();
      await addTx(foodId, 'Cafe', at: DateTime(2026, 7, 5));

      await pumpTransactionsScreen(tester);

      expect(
        tester.getSize(find.byKey(const ValueKey('txn-all-time-chip'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(find.bySemanticsLabel('All time'), findsOneWidget);

      handle.dispose();
      await drainPendingTimers(tester);
    });
  });
}
