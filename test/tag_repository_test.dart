import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;

  setUp(() async {
    db = openTestDatabase();
    foodId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Food',
        color: '#FF7043',
        icon: 'restaurant',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() => db.close());

  TagsCompanion tag({String name = 'Work', String color = '#42A5F5'}) =>
      TagsCompanion.insert(name: name, color: color);

  Future<int> makeTransaction({int amountPaise = 1000}) =>
      db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: amountPaise,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );

  test('create + getById round-trips a tag', () async {
    final id = await db.tagRepository.create(tag());

    final result = await db.tagRepository.getById(id);

    expect(result, isNotNull);
    expect(result!.name, 'Work');
    expect(result.color, '#42A5F5');
  });

  test('getById returns null for a missing id', () async {
    expect(await db.tagRepository.getById(999), isNull);
  });

  test('getAll returns every tag ordered by name', () async {
    await db.tagRepository.create(tag(name: 'Zeta'));
    await db.tagRepository.create(tag(name: 'Alpha'));

    final all = await db.tagRepository.getAll();

    expect(all.map((t) => t.name), ['Alpha', 'Zeta']);
  });

  test('watchAll emits a new list whenever a tag changes', () async {
    final emissions = <int>[];
    final sub = db.tagRepository.watchAll().listen(
      (rows) => emissions.add(rows.length),
    );
    addTearDown(sub.cancel);

    await pumpEventQueue();
    await db.tagRepository.create(tag());
    await pumpEventQueue();

    expect(emissions, [0, 1]);
  });

  test('updateTag persists changed fields', () async {
    final id = await db.tagRepository.create(tag());

    final rows = await db.tagRepository.updateTag(
      id,
      const TagsCompanion(name: Value('Personal'), color: Value('#AB47BC')),
    );
    final updated = await db.tagRepository.getById(id);

    expect(rows, 1);
    expect(updated!.name, 'Personal');
    expect(updated.color, '#AB47BC');
  });

  test('deleteTag removes the row', () async {
    final id = await db.tagRepository.create(tag());

    final rows = await db.tagRepository.deleteTag(id);

    expect(rows, 1);
    expect(await db.tagRepository.getById(id), isNull);
  });

  test(
    'deleting a tag removes its transaction links but leaves the transaction itself',
    () async {
      final tagId = await db.tagRepository.create(tag());
      final txId = await makeTransaction();
      await db.tagRepository.setTagsForTransaction(txId, [tagId]);

      await db.tagRepository.deleteTag(tagId);

      expect(await db.tagRepository.tagsForTransaction(txId), isEmpty);
      expect(await db.transactionRepository.getById(txId), isNotNull);
    },
  );

  test(
    'deleting a transaction removes its tag links but leaves the tag itself',
    () async {
      final tagId = await db.tagRepository.create(tag());
      final txId = await makeTransaction();
      await db.tagRepository.setTagsForTransaction(txId, [tagId]);

      await db.transactionRepository.deleteTransaction(txId);

      expect(await db.tagRepository.getById(tagId), isNotNull);
      expect((await db.tagRepository.watchAllLinks().first), isEmpty);
    },
  );

  group('tagsForTransaction / setTagsForTransaction', () {
    test('a transaction starts with no tags', () async {
      final txId = await makeTransaction();
      expect(await db.tagRepository.tagsForTransaction(txId), isEmpty);
    });

    test('sets tags on a transaction, name-ordered', () async {
      final txId = await makeTransaction();
      final zeta = await db.tagRepository.create(tag(name: 'Zeta'));
      final alpha = await db.tagRepository.create(tag(name: 'Alpha'));

      await db.tagRepository.setTagsForTransaction(txId, [zeta, alpha]);

      final result = await db.tagRepository.tagsForTransaction(txId);
      expect(result.map((t) => t.name), ['Alpha', 'Zeta']);
    });

    test('replaces the previous set rather than appending', () async {
      final txId = await makeTransaction();
      final work = await db.tagRepository.create(tag(name: 'Work'));
      final personal = await db.tagRepository.create(tag(name: 'Personal'));

      await db.tagRepository.setTagsForTransaction(txId, [work]);
      await db.tagRepository.setTagsForTransaction(txId, [personal]);

      final result = await db.tagRepository.tagsForTransaction(txId);
      expect(result.map((t) => t.id), [personal]);
    });

    test('an empty list clears every tag', () async {
      final txId = await makeTransaction();
      final work = await db.tagRepository.create(tag(name: 'Work'));
      await db.tagRepository.setTagsForTransaction(txId, [work]);

      await db.tagRepository.setTagsForTransaction(txId, []);

      expect(await db.tagRepository.tagsForTransaction(txId), isEmpty);
    });

    test('duplicate ids in the input are deduped', () async {
      final txId = await makeTransaction();
      final work = await db.tagRepository.create(tag(name: 'Work'));

      await db.tagRepository.setTagsForTransaction(txId, [work, work]);

      final result = await db.tagRepository.tagsForTransaction(txId);
      expect(result, hasLength(1));
    });

    test('tags on one transaction do not leak onto another', () async {
      final txA = await makeTransaction();
      final txB = await makeTransaction();
      final work = await db.tagRepository.create(tag(name: 'Work'));

      await db.tagRepository.setTagsForTransaction(txA, [work]);

      expect(await db.tagRepository.tagsForTransaction(txB), isEmpty);
    });
  });

  test(
    'watchAllLinks emits every transaction-tag link across all transactions',
    () async {
      final txA = await makeTransaction();
      final txB = await makeTransaction();
      final work = await db.tagRepository.create(tag(name: 'Work'));
      final personal = await db.tagRepository.create(tag(name: 'Personal'));

      await db.tagRepository.setTagsForTransaction(txA, [work]);
      await db.tagRepository.setTagsForTransaction(txB, [work, personal]);

      final links = await db.tagRepository.watchAllLinks().first;
      expect(links, hasLength(3));
    },
  );
}
