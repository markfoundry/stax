// deleteForUndo / restoreDeleted: a deleted transaction comes back as the
// same row (id, every field, stamps), with its tags and capture links.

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

  Future<int> addTx({
    String? payee,
    int? accountId,
    int amountPaise = 12000,
    DateTime? at,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: amountPaise,
      type: TransactionType.expense,
      categoryId: foodId,
      accountId: Value(accountId),
      payee: Value(payee),
      note: const Value('lunch'),
      occurredAt: at ?? DateTime(2026, 7, 5, 13, 30),
      source: const Value(TransactionSource.scan),
      receiptPath: const Value('/receipts/a.jpg'),
    ),
  );

  Future<int> addTag(String name) => db.tagRepository.create(
    TagsCompanion.insert(name: name, color: '#42A5F5'),
  );

  Future<int> addCapture({int? transactionId, int? duplicateOf}) => db
      .into(db.pendingCaptures)
      .insert(
        PendingCapturesCompanion.insert(
          fingerprint: 'fp-${transactionId ?? 'dup'}-${duplicateOf ?? 'none'}',
          status: CaptureStatus.pending,
          sender: 'AX-BANK',
          amountPaise: 12000,
          type: TransactionType.expense,
          occurredAt: DateTime(2026, 7, 5),
          transactionId: Value(transactionId),
          possibleDuplicateOf: Value(duplicateOf),
        ),
      );

  test(
    'restores the exact row: same id, fields, source, receipt, stamps',
    () async {
      final id = await addTx(payee: 'Cafe');
      final original = (await db.transactionRepository.getById(id))!;

      final deleted = await db.transactionRepository.deleteForUndo(id);
      expect(deleted, isNotNull);
      expect(await db.transactionRepository.getById(id), isNull);

      expect(await db.transactionRepository.restoreDeleted(deleted!), isTrue);

      final back = await db.transactionRepository.getById(id);
      expect(back, original);
      expect(back!.source, TransactionSource.scan);
      expect(back.receiptPath, '/receipts/a.jpg');
      expect(back.updatedAt, original.updatedAt);
    },
  );

  test('restores the tag links', () async {
    final id = await addTx(payee: 'Cafe');
    final work = await addTag('Work');
    final trip = await addTag('Trip');
    await db.tagRepository.setTagsForTransaction(id, [work, trip]);

    final deleted = await db.transactionRepository.deleteForUndo(id);
    expect(deleted!.tagIds, unorderedEquals([work, trip]));
    // The links went with the row.
    expect(await db.tagRepository.watchAllLinks().first, isEmpty);

    await db.transactionRepository.restoreDeleted(deleted);

    final links = await db.tagRepository.watchAllLinks().first;
    expect(links.map((l) => (l.transactionId, l.tagId)).toSet(), {
      (id, work),
      (id, trip),
    });
  });

  test('skips a tag that was deleted in the meantime', () async {
    final id = await addTx();
    final work = await addTag('Work');
    final trip = await addTag('Trip');
    await db.tagRepository.setTagsForTransaction(id, [work, trip]);

    final deleted = await db.transactionRepository.deleteForUndo(id);
    await db.tagRepository.deleteTag(trip);
    await db.transactionRepository.restoreDeleted(deleted!);

    final tags = await db.tagRepository.tagsForTransaction(id);
    expect(tags.map((t) => t.id), [work]);
  });

  test('re-points the pending captures the delete cleared', () async {
    final id = await addTx();
    final linked = await addCapture(transactionId: id);
    final duplicate = await addCapture(duplicateOf: id);

    final deleted = await db.transactionRepository.deleteForUndo(id);
    expect(deleted!.linkedCaptureIds, [linked]);
    expect(deleted.duplicateCaptureIds, [duplicate]);

    Future<PendingCapture> capture(int cid) => (db.select(
      db.pendingCaptures,
    )..where((c) => c.id.equals(cid))).getSingle();
    expect((await capture(linked)).transactionId, isNull);
    expect((await capture(duplicate)).possibleDuplicateOf, isNull);

    await db.transactionRepository.restoreDeleted(deleted);

    expect((await capture(linked)).transactionId, id);
    expect((await capture(duplicate)).possibleDuplicateOf, id);
  });

  test('a capture linked elsewhere since is left alone', () async {
    final id = await addTx();
    final other = await addTx(payee: 'Other');
    final linked = await addCapture(transactionId: id);

    final deleted = await db.transactionRepository.deleteForUndo(id);
    await (db.update(db.pendingCaptures)..where((c) => c.id.equals(linked)))
        .write(PendingCapturesCompanion(transactionId: Value(other)));
    await db.transactionRepository.restoreDeleted(deleted!);

    final row = await (db.select(
      db.pendingCaptures,
    )..where((c) => c.id.equals(linked))).getSingle();
    expect(row.transactionId, other);
  });

  test('works after other rows were added or removed in between', () async {
    final a = await addTx(payee: 'A');
    final b = await addTx(payee: 'B');
    final deleted = await db.transactionRepository.deleteForUndo(b);

    // A newer row never takes the freed id (AUTOINCREMENT).
    final c = await addTx(payee: 'C');
    expect(c, greaterThan(b));
    await db.transactionRepository.deleteTransaction(a);

    expect(await db.transactionRepository.restoreDeleted(deleted!), isTrue);
    final ids = (await db.transactionRepository.getAll()).map((t) => t.id);
    expect(ids, unorderedEquals([b, c]));
  });

  test('two deletes are each restorable, in either order', () async {
    final a = await addTx(payee: 'A');
    final b = await addTx(payee: 'B');
    final delA = await db.transactionRepository.deleteForUndo(a);
    final delB = await db.transactionRepository.deleteForUndo(b);

    expect(await db.transactionRepository.restoreDeleted(delB!), isTrue);
    expect(await db.transactionRepository.restoreDeleted(delA!), isTrue);

    expect(
      (await db.transactionRepository.getAll()).map((t) => t.payee),
      unorderedEquals(['A', 'B']),
    );
  });

  test('restoring twice does not duplicate or overwrite', () async {
    final id = await addTx(payee: 'Cafe');
    final deleted = await db.transactionRepository.deleteForUndo(id);

    expect(await db.transactionRepository.restoreDeleted(deleted!), isTrue);
    expect(await db.transactionRepository.restoreDeleted(deleted), isFalse);
    expect(await db.transactionRepository.getAll(), hasLength(1));
  });

  test(
    'refuses when the id is taken again, leaving the other row alone',
    () async {
      final id = await addTx(payee: 'Cafe');
      final deleted = await db.transactionRepository.deleteForUndo(id);
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          id: Value(id),
          amountPaise: 1,
          type: TransactionType.income,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 6),
        ),
      );

      expect(await db.transactionRepository.restoreDeleted(deleted!), isFalse);
      final row = await db.transactionRepository.getById(id);
      expect(row!.amountPaise, 1);
    },
  );

  test('refuses when the category is gone, adding nothing', () async {
    final id = await addTx();
    final deleted = await db.transactionRepository.deleteForUndo(id);
    await (db.delete(db.categories)..where((c) => c.id.equals(foodId))).go();

    expect(await db.transactionRepository.restoreDeleted(deleted!), isFalse);
    expect(await db.transactionRepository.getAll(), isEmpty);
  });

  test('drops an account deleted in the meantime instead of failing', () async {
    final accountId = await db.accountRepository.create(
      AccountsCompanion.insert(name: 'Wallet', type: 'cash', color: '#66BB6A'),
    );
    final id = await addTx(accountId: accountId);
    final deleted = await db.transactionRepository.deleteForUndo(id);
    await (db.delete(db.accounts)..where((a) => a.id.equals(accountId))).go();

    expect(await db.transactionRepository.restoreDeleted(deleted!), isTrue);
    expect((await db.transactionRepository.getById(id))!.accountId, isNull);
  });

  test('deleteForUndo on a missing id is a no-op returning null', () async {
    expect(await db.transactionRepository.deleteForUndo(999), isNull);
  });
}
