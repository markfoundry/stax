// Dedicated widget test for TagsScreen's create -> edit -> delete loop (see
// widget_test.dart's header comment on why this can't be exercised through
// the full app shell).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/settings/tags_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  Future<void> pumpTagsScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const TagsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Drift's watch() streams stay open indefinitely, so pumpAndSettle right
  /// after pumpWidget would hang forever - but it's safe (and required, per
  /// widget_test.dart) once the tree is torn down at the end of a test.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('shows the empty state with no tags', (tester) async {
    db = openTestDatabase();
    await pumpTagsScreen(tester);

    expect(find.text('No tags yet'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Add tag creates it via the form sheet', (tester) async {
    db = openTestDatabase();
    await pumpTagsScreen(tester);

    await tester.tap(find.text('+ Add tag'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The sheet's title and its (not-yet-editing) save button both read
    // "Add tag" - two matches confirms the sheet is open.
    expect(find.text('Add tag'), findsNWidgets(2));
    await tester.enterText(
      find.byKey(const ValueKey('tag-name-field')),
      'Work',
    );
    await tester.tap(find.byKey(const ValueKey('tag-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Work'), findsOneWidget);
    final created = (await db.tagRepository.getAll()).firstWhere(
      (t) => t.name == 'Work',
    );
    expect(created.color, isNotEmpty);

    await drainPendingTimers(tester);
  });

  testWidgets('Tapping a tag opens edit mode and renaming updates it', (
    tester,
  ) async {
    db = openTestDatabase();
    await db.tagRepository.create(
      TagsCompanion.insert(name: 'Errands', color: '#42A5F5'),
    );
    await pumpTagsScreen(tester);

    await tester.tap(find.text('Errands'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit tag'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('tag-name-field')),
      'Chores',
    );
    await tester.tap(find.byKey(const ValueKey('tag-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Chores'), findsOneWidget);
    expect(find.text('Errands'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('Picking a color persists it', (tester) async {
    db = openTestDatabase();
    await pumpTagsScreen(tester);

    await tester.tap(find.text('+ Add tag'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const ValueKey('tag-name-field')),
      'Travel',
    );
    // Swatches have no individual keys/text - tap the second one directly.
    final swatch = find.byWidgetPredicate((w) => w is GestureDetector).at(1);
    await tester.tap(swatch);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tag-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final created = (await db.tagRepository.getAll()).firstWhere(
      (t) => t.name == 'Travel',
    );
    expect(created.color, isNotEmpty);

    await drainPendingTimers(tester);
  });

  testWidgets('Deleting a tag removes it and untags any transaction using it', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.first.id;
    final txId = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 1000,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
    await db.tagRepository.setTagsForTransaction(txId, [tagId]);

    await pumpTagsScreen(tester);

    await tester.tap(find.text('Work'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('tag-delete-link')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Delete this tag?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Work'), findsNothing);
    expect(await db.tagRepository.getById(tagId), isNull);
    expect(await db.tagRepository.tagsForTransaction(txId), isEmpty);
    // Deleting the tag must not touch the transaction itself.
    expect(await db.transactionRepository.getById(txId), isNotNull);

    await drainPendingTimers(tester);
  });

  testWidgets('Cancelling the delete confirmation keeps the tag', (
    tester,
  ) async {
    db = openTestDatabase();
    await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    await pumpTagsScreen(tester);

    await tester.tap(find.text('Work'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('tag-delete-link')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit tag'), findsOneWidget); // sheet still open
    final tags = await db.tagRepository.getAll();
    expect(tags.any((t) => t.name == 'Work'), isTrue);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Saving with a blank name shows a message and does not create a tag',
    (tester) async {
      db = openTestDatabase();
      await pumpTagsScreen(tester);

      await tester.tap(find.text('+ Add tag'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const ValueKey('tag-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Enter a tag name'), findsOneWidget);
      expect(await db.tagRepository.getAll(), isEmpty);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('a case variant of an existing tag is refused with a message', (
    tester,
  ) async {
    db = openTestDatabase();
    await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    await pumpTagsScreen(tester);

    await tester.tap(find.text('+ Add tag'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('tag-name-field')),
      ' work ',
    );
    await tester.tap(find.byKey(const ValueKey('tag-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('A tag named "work" already exists'), findsOneWidget);
    // Sheet is still open and nothing was written.
    expect(find.byKey(const ValueKey('tag-name-field')), findsOneWidget);
    expect(await db.tagRepository.getAll(), hasLength(1));

    await drainPendingTimers(tester);
  });
}
