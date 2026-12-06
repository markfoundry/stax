// Dedicated widget test for CategoriesScreen's create -> edit -> delete
// loop, plus the delete-reassign guard (see widget_test.dart's header
// comment on why this can't be exercised through the full app shell).

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/settings/categories_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  Future<void> pumpCategoriesScreen(WidgetTester tester) async {
    // Tall enough that the whole create/edit sheet (name, kind, 8 color
    // swatches, 24 icons, save + delete) renders without needing to scroll
    // to reach an off-screen control mid-test.
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const CategoriesScreen(),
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

  testWidgets('Add category creates it via the form sheet', (tester) async {
    db = openTestDatabase(seed: true);
    await pumpCategoriesScreen(tester);

    await tester.tap(find.text('+ Add category'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The sheet's title and its (not-yet-editing) save button both read
    // "Add category" - two matches, not one, confirms the sheet is open.
    expect(find.text('Add category'), findsNWidgets(2));
    await tester.enterText(
      find.byKey(const ValueKey('category-name-field')),
      'Subscriptions',
    );
    await tester.tap(find.byKey(const ValueKey('category-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Subscriptions'), findsOneWidget);
    final created = (await db.categoryRepository.getAll()).firstWhere(
      (c) => c.name == 'Subscriptions',
    );
    expect(created.kind, CategoryKind.expense); // default kind
    expect(created.icon, 'category'); // default icon

    await drainPendingTimers(tester);
  });

  testWidgets('Tapping a category opens edit mode and renaming updates it', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpCategoriesScreen(tester);

    await tester.tap(find.text('Health'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit category'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('category-name-field')),
      'Wellness',
    );
    await tester.tap(find.byKey(const ValueKey('category-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Wellness'), findsOneWidget);
    expect(find.text('Health'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('Picking a color and icon persists them', (tester) async {
    db = openTestDatabase(seed: true);
    await pumpCategoriesScreen(tester);

    await tester.tap(find.text('+ Add category'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const ValueKey('category-name-field')),
      'Pet care',
    );
    await tester.tap(find.byIcon(Icons.pets));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('category-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final created = (await db.categoryRepository.getAll()).firstWhere(
      (c) => c.name == 'Pet care',
    );
    expect(created.icon, 'pets');

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Deleting a category with transactions reassigns them to Other instead of orphaning',
    (tester) async {
      db = openTestDatabase(seed: true);
      final categories = await db.categoryRepository.getAll();
      final entertainmentId = categories
          .firstWhere((c) => c.name == 'Entertainment')
          .id;
      final otherId = categories.firstWhere((c) => c.name == 'Other').id;

      final txId = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 49900,
          type: TransactionType.expense,
          categoryId: entertainmentId,
          payee: const Value('Netflix'),
          occurredAt: DateTime(2026, 7, 1),
        ),
      );

      await pumpCategoriesScreen(tester);

      await tester.tap(find.text('Entertainment'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const ValueKey('category-delete-link')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Delete this category?'), findsOneWidget);
      // The guard's whole point: tell the user what's about to move, not
      // just claim a bare "delete."
      expect(find.textContaining('moved to "Other"'), findsOneWidget);
      expect(find.textContaining('1 transaction'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final updatedTx = await db.transactionRepository.getById(txId);
      expect(updatedTx!.categoryId, otherId); // reassigned, not orphaned
      expect(await db.categoryRepository.getById(entertainmentId), isNull);
      expect(find.text('Entertainment'), findsNothing);

      await drainPendingTimers(tester);
    },
  );

  testWidgets(
    'Deleting a category with no references shows a plain confirmation',
    (tester) async {
      db = openTestDatabase(seed: true);
      await pumpCategoriesScreen(tester);

      await tester.tap(find.text('Health')); // nothing references Health here
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const ValueKey('category-delete-link')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text(
          'This category will be permanently removed. This cannot be undone.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Health'), findsNothing);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('The Other category cannot be deleted', (tester) async {
    db = openTestDatabase(seed: true);
    await pumpCategoriesScreen(tester);

    await tester.tap(find.text('Other'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('category-delete-link')), findsNothing);
    expect(find.textContaining("can't be deleted"), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Cancelling the delete confirmation keeps the category', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpCategoriesScreen(tester);

    await tester.tap(find.text('Health'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('category-delete-link')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit category'), findsOneWidget); // sheet still open
    final categories = await db.categoryRepository.getAll();
    expect(categories.any((c) => c.name == 'Health'), isTrue);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'a case variant of an existing category is refused with a message',
    (tester) async {
      db = openTestDatabase(seed: true);
      final before = (await db.categoryRepository.getAll()).length;
      await pumpCategoriesScreen(tester);

      await tester.tap(find.text('+ Add category'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const ValueKey('category-name-field')),
        'health',
      );
      await tester.tap(find.byKey(const ValueKey('category-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.text('A category named "health" already exists'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('category-name-field')), findsOneWidget);
      expect(await db.categoryRepository.getAll(), hasLength(before));

      await drainPendingTimers(tester);
    },
  );
}
