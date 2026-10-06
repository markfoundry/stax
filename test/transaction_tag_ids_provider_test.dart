// Regression cover for transactionTagIdsProvider's staleness.
//
// It used to be a plain (non-autoDispose) FutureProvider.family that read
// the tag repository exactly once. Nothing in the app calls ref.invalidate,
// so the first result was cached for the life of the process: after
// removing a tag and saving, reopening the same transaction re-seeded
// AddScreen's selection from the stale list and silently re-attached the
// tag the user had just removed.
//
// Tested at the provider level rather than by mounting AddScreen twice -
// the staleness is a property of the provider's caching, and proving it
// through two full screen mounts depends on how the test harness reuses
// the ProviderScope element.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int categoryId;

  setUp(() async {
    db = openTestDatabase();
    categoryId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Food',
        color: '#FF7043',
        icon: 'restaurant',
        kind: CategoryKind.expense,
      ),
    );
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
  });

  tearDown(() {
    container.dispose();
    return db.close();
  });

  /// Holds a live listener for the duration of the test.
  ///
  /// The provider is autoDispose, so a bare `container.read(...future)` with
  /// no listener disposes it before the underlying stream emits and the
  /// future never completes. Keeping the subscription open also makes this
  /// the stronger assertion: the value has to stay current while something
  /// is actively watching, not merely be refetched after a remount.
  Future<List<int>> watchTagIds(int txId) {
    final provider = transactionTagIdsProvider(txId);
    addTearDown(container.listen(provider, (_, _) {}).close);
    return container.read(provider.future);
  }

  Future<int> makeTransaction() => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 12500,
      type: TransactionType.expense,
      categoryId: categoryId,
      occurredAt: DateTime(2026, 7, 4),
    ),
  );

  test('reflects a tag removal instead of serving a cached list', () async {
    final txId = await makeTransaction();
    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Travel', color: '#42A5F5'),
    );
    await db.tagRepository.setTagsForTransaction(txId, [tagId]);

    // First read - populates whatever cache the provider keeps.
    expect(await watchTagIds(txId), [tagId]);

    await db.tagRepository.setTagsForTransaction(txId, []);
    // Let the drift link stream emit and the derived provider recompute.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Same container, same transaction id. The old implementation returned
    // the cached [tagId] here, which is what resurrected the tag.
    expect(
      await watchTagIds(txId),
      isEmpty,
      reason: 'a removed tag must not come back on the next read',
    );
  });

  test('reflects a tag being added after the first read', () async {
    final txId = await makeTransaction();

    expect(await watchTagIds(txId), isEmpty);

    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    await db.tagRepository.setTagsForTransaction(txId, [tagId]);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(await watchTagIds(txId), [tagId]);
  });

  test('keeps each transaction\'s tags separate', () async {
    final first = await makeTransaction();
    final second = await makeTransaction();
    final tagId = await db.tagRepository.create(
      TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
    );
    await db.tagRepository.setTagsForTransaction(first, [tagId]);

    expect(await watchTagIds(first), [tagId]);
    expect(await watchTagIds(second), isEmpty);
  });
}
