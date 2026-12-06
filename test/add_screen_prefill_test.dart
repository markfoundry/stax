// Widget test for AddScreen's `prefill` constructor param - the scan/share
// route (see add_screen_edit_test.dart for the equivalent `editing` route).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/receipt_scan/parsed_receipt.dart';
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'memory_receipt_store.dart';
import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  final receipts = MemoryReceiptStore();
  setUp(receipts.files.clear);

  /// Same harness as add_screen_edit_test.dart's pumpEditingAddScreen - a
  /// real (poppable) route underneath, and a tall surface so the ListView
  /// isn't cut short by sliver virtualization.
  Future<void> pumpPrefilledAddScreen(
    WidgetTester tester,
    ParsedReceipt prefill,
  ) async {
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
                  MaterialPageRoute(
                    builder: (_) => AddScreen(prefill: prefill),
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
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'prefills amount and payee, and saves with the guessed category, source and receipt',
    (tester) async {
      await pumpPrefilledAddScreen(
        tester,
        const ParsedReceipt(
          amountPaise: 48000,
          payee: 'Swiggy',
          categoryGuess: 'food',
          source: TransactionSource.scan,
          receiptPath: '/tmp/receipt.jpg',
        ),
      );
      // Nothing is copied while the screen is only open.
      expect(receipts.files, isEmpty);

      expect(find.text('New expense'), findsOneWidget);
      expect(find.text('480'), findsOneWidget);
      expect(find.text('Swiggy'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final saved = (await db.transactionRepository.getAll()).single;
      expect(saved.amountPaise, 48000);
      expect(saved.payee, 'Swiggy');
      expect(saved.source, TransactionSource.scan);
      // Saving is what copies the shared image into the app.
      expect(receipts.files, {saved.receiptPath: '/tmp/receipt.jpg'});

      final food = (await db.categoryRepository.getAll()).firstWhere(
        (c) => c.name == 'Food & Dining',
      );
      expect(saved.categoryId, food.id);

      await drainPendingTimers(tester);
    },
  );

  testWidgets(
    'a non-INR amount is left blank with a caveat note instead of a wrong number',
    (tester) async {
      await pumpPrefilledAddScreen(
        tester,
        const ParsedReceipt(
          amountPaise: 4800,
          currencyCode: 'USD',
          payee: 'Coffee House',
          source: TransactionSource.share,
        ),
      );

      // 4800 paise would render as "48" if (wrongly) treated as INR paise.
      expect(find.text('48'), findsNothing);
      expect(find.textContaining('USD'), findsOneWidget);

      await drainPendingTimers(tester);
    },
  );

  testWidgets(
    'an unrecognized merchant falls back to the same default the manual flow uses',
    (tester) async {
      await pumpPrefilledAddScreen(
        tester,
        const ParsedReceipt(
          amountPaise: 10000,
          payee: 'Some Random Shop',
          source: TransactionSource.share,
        ),
      );

      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final saved = (await db.transactionRepository.getAll()).single;
      expect(saved.source, TransactionSource.share);
      final categories = await db.categoryRepository.getAll();
      expect(saved.categoryId, categories.first.id);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('a new save pops true so the shell plays The Settle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Object? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => const AddScreen(
                        prefill: ParsedReceipt(
                          amountPaise: 48000,
                          categoryGuess: 'food',
                          source: TransactionSource.scan,
                        ),
                      ),
                    ),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(result, isTrue);
    await drainPendingTimers(tester);
  });

  testWidgets('closing a shared receipt without saving leaves no file', (
    tester,
  ) async {
    await pumpPrefilledAddScreen(
      tester,
      const ParsedReceipt(
        payee: 'Swiggy',
        source: TransactionSource.share,
        receiptPath: '/cache/shared.jpg',
      ),
    );
    expect(find.text('New expense'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // No amount was typed, so there is nothing to confirm discarding.
    expect(find.text('New expense'), findsNothing);

    expect(receipts.files, isEmpty);
    expect(await db.transactionRepository.getAll(), isEmpty);
    await drainPendingTimers(tester);
  });

  testWidgets('a receipt that cannot be copied still saves the entry', (
    tester,
  ) async {
    receipts.failSaves = true;
    addTearDown(() => receipts.failSaves = false);
    await pumpPrefilledAddScreen(
      tester,
      const ParsedReceipt(
        amountPaise: 48000,
        payee: 'Swiggy',
        source: TransactionSource.share,
        receiptPath: '/cache/gone.jpg',
      ),
    );
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final saved = (await db.transactionRepository.getAll()).single;
    expect(saved.amountPaise, 48000);
    expect(saved.receiptPath, isNull);
    await drainPendingTimers(tester);
  });
}
