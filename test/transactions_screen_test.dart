// Dedicated widget test for TransactionsScreen (see widget_test.dart's
// header comment on why this can't be exercised through the full app shell -
// IndexedStack only ever treats the selected tab as "onstage").

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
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

  testWidgets('swipe-to-delete asks for confirmation, then removes the row', (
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

    await pumpTransactionsScreen(tester);

    await tester.drag(find.text('Cafe'), const Offset(-500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Delete this entry?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await db.transactionRepository.getById(txId), isNull);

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

    await tester.drag(find.text('Cafe'), const Offset(-500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();

    expect(find.text('Could not delete that entry'), findsOneWidget);
    expect(find.text('Cafe'), findsOneWidget);
    expect(await db.transactionRepository.getById(txId), isNotNull);

    await drainPendingTimers(tester);
  });
}
