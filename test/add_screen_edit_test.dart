// Dedicated widget test for AddScreen's edit mode (see widget_test.dart's
// header comment on why this can't be exercised through the full app shell).

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'memory_receipt_store.dart';
import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late int txId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    txId = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 48000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Swiggy'),
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
  });

  tearDown(() => db.close());

  /// Pushes AddScreen(editing: tx) on top of a real (poppable) route, same
  /// as how TransactionsScreen reaches it - avoids popping the last/only
  /// route in the Navigator, which AddScreen's close/save/delete all do.
  Future<void> pumpEditingAddScreen(WidgetTester tester, Transaction tx) async {
    // AddScreen's ListView (amount + category grid + fields + save/delete)
    // is taller than the default 800x600 test surface, which would
    // otherwise leave the lower rows un-built (sliver virtualization) - same
    // fix and same size as widget_test.dart uses for Home.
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
                  MaterialPageRoute(builder: (_) => AddScreen(editing: tx)),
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

  testWidgets('prefills every field from the transaction being edited', (
    tester,
  ) async {
    final tx = (await db.transactionRepository.getById(txId))!;
    await pumpEditingAddScreen(tester, tx);

    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('480'), findsOneWidget); // 48000 paise -> "480"
    expect(find.text('Swiggy'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text('Delete transaction'), findsOneWidget);
    // Edit mode drops the batch-entry affordance - it only makes sense when
    // creating multiple new entries in a row.
    expect(find.text('Save & add another'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Delete transaction asks for confirmation, then removes the row',
    (tester) async {
      final tx = (await db.transactionRepository.getById(txId))!;
      await pumpEditingAddScreen(tester, tx);

      await tester.tap(find.text('Delete transaction'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Delete this entry?'), findsOneWidget);
      // Still present - confirmation hasn't happened yet.
      expect(await db.transactionRepository.getById(txId), isNotNull);

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(await db.transactionRepository.getById(txId), isNull);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('Cancelling the delete confirmation keeps the transaction', (
    tester,
  ) async {
    final tx = (await db.transactionRepository.getById(txId))!;
    await pumpEditingAddScreen(tester, tx);

    await tester.tap(find.text('Delete transaction'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(await db.transactionRepository.getById(txId), isNotNull);
    // Still on the edit screen, not popped.
    expect(find.text('Edit'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Save changes updates the existing row via updateTransaction', (
    tester,
  ) async {
    final tx = (await db.transactionRepository.getById(txId))!;
    await pumpEditingAddScreen(tester, tx);

    await tester.enterText(find.text('480'), '600');
    // Typing in the amount brings up the pad, whose Save key takes over
    // from the bar's "Save changes".
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final updated = await db.transactionRepository.getById(txId);
    expect(updated!.amountPaise, 60000);
    expect(updated.payee, 'Swiggy'); // untouched fields survive the edit

    await drainPendingTimers(tester);
  });

  testWidgets('deleting an entry deletes its receipt image', (tester) async {
    final receipts = MemoryReceiptStore();
    final path = receipts.put('swiggy.jpg');
    await db.transactionRepository.updateTransaction(
      txId,
      TransactionsCompanion(receiptPath: Value(path)),
    );
    final tx = (await db.transactionRepository.getById(txId))!;

    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          receiptStoreProvider.overrideWithValue(() async => receipts),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => AddScreen(editing: tx)),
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
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('add-delete-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Cancelled: both stay.
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(receipts.files.keys, [path]);

    await tester.tap(find.byKey(const ValueKey('add-delete-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(await db.transactionRepository.getById(txId), isNull);
    expect(receipts.files, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
