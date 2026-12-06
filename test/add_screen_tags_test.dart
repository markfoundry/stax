// Widget test for AddScreen's tag chips: attaching tags on create, prefilling
// them on edit, toggling, and creating a tag inline (see add_screen_edit_test
// .dart / add_screen_prefill_test.dart for the equivalent editing/prefill
// routes this mirrors).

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
  late int foodId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
  });

  tearDown(() => db.close());

  /// Same harness as add_screen_edit_test.dart / add_screen_prefill_test
  /// .dart: a real (poppable) route underneath, and a tall surface so the
  /// ListView (now including the tag chips) isn't cut short by sliver
  /// virtualization.
  Future<void> pumpAddScreen(
    WidgetTester tester, {
    Transaction? editing,
  }) async {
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
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<int> makeTransaction() => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 12000,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: DateTime(2026, 7, 1),
    ),
  );

  testWidgets(
    'selecting a tag chip and saving attaches it to a new transaction',
    (tester) async {
      final tagId = await db.tagRepository.create(
        TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
      );
      await pumpAddScreen(tester);

      await tester.enterText(find.byType(TextField).first, '199');
      await tester.tap(find.byKey(ValueKey('add-tag-chip-$tagId')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final saved = (await db.transactionRepository.getAll()).single;
      final tags = await db.tagRepository.tagsForTransaction(saved.id);
      expect(tags.map((t) => t.id), [tagId]);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('editing a transaction prefills its existing tags', (
    tester,
  ) async {
    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    final txId = await makeTransaction();
    await db.tagRepository.setTagsForTransaction(txId, [tagId]);
    final tx = (await db.transactionRepository.getById(txId))!;

    await pumpAddScreen(tester, editing: tx);
    // Give transactionTagIdsProvider's FutureProvider a beat to resolve and
    // seed the selection.
    await tester.pump(const Duration(milliseconds: 200));

    // Save without touching tags. _save() now refuses to run until the
    // seed has landed, so this can no longer wipe the tag - see the
    // 'saving before tags load' test below.
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final tags = await db.tagRepository.tagsForTransaction(txId);
    expect(tags.map((t) => t.id), [tagId]);

    await drainPendingTimers(tester);
  });

  testWidgets('deselecting a prefilled tag chip removes it on save', (
    tester,
  ) async {
    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    final txId = await makeTransaction();
    await db.tagRepository.setTagsForTransaction(txId, [tagId]);
    final tx = (await db.transactionRepository.getById(txId))!;

    await pumpAddScreen(tester, editing: tx);
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byKey(ValueKey('add-tag-chip-$tagId')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(await db.tagRepository.tagsForTransaction(txId), isEmpty);

    await drainPendingTimers(tester);
  });

  testWidgets('creating a tag inline selects it immediately', (tester) async {
    await pumpAddScreen(tester);

    await tester.enterText(find.byType(TextField).first, '199');
    await tester.tap(find.byKey(const ValueKey('add-tag-new-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Add tag'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('tag-name-field')),
      'Errands',
    );
    await tester.tap(find.byKey(const ValueKey('tag-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Back on AddScreen with the new tag already selected - save and check.
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final saved = (await db.transactionRepository.getAll()).single;
    final tags = await db.tagRepository.tagsForTransaction(saved.id);
    expect(tags.map((t) => t.name), ['Errands']);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Save & add another clears the tag selection for the next entry',
    (tester) async {
      final tagId = await db.tagRepository.create(
        TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
      );
      await pumpAddScreen(tester);

      await tester.enterText(find.byType(TextField).first, '199');
      await tester.tap(find.byKey(ValueKey('add-tag-chip-$tagId')));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('add-save-and-add-another-btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField).first, '250');
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final all = await db.transactionRepository.getAll();
      expect(all, hasLength(2));
      final first = all.firstWhere((t) => t.amountPaise == 19900);
      final second = all.firstWhere((t) => t.amountPaise == 25000);
      expect(
        (await db.tagRepository.tagsForTransaction(first.id)).map((t) => t.id),
        [tagId],
      );
      expect(await db.tagRepository.tagsForTransaction(second.id), isEmpty);

      await drainPendingTimers(tester);
    },
  );

  testWidgets('saving before tags load is refused rather than wiping them', (
    tester,
  ) async {
    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    final txId = await makeTransaction();
    await db.tagRepository.setTagsForTransaction(txId, [tagId]);
    final tx = (await db.transactionRepository.getById(txId))!;

    await pumpAddScreen(tester, editing: tx);
    // Deliberately do NOT wait for the seed - tap Save immediately.
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();

    expect(
      await db.tagRepository.tagsForTransaction(txId),
      hasLength(1),
      reason: 'an unseeded save must not strip the existing tags',
    );

    await tester.pump(const Duration(milliseconds: 300));
    await drainPendingTimers(tester);
  });
}
