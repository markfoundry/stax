// Receipt images: copied only when an entry is saved, deleted with the
// entry and by Erase all data, and tidied at start. The rules run against
// an in-memory folder; the directory store and the Erase wipe against a
// temporary directory.

import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup/snapshot_store_io.dart';
import 'package:stax/services/erase_service.dart';
import 'package:stax/services/receipt_scan/receipt_store.dart';
import 'package:stax/services/receipt_scan/receipt_store_io.dart';

import 'memory_receipt_store.dart';
import 'memory_snapshot_store.dart';
import 'test_utils.dart';

class _BrokenReceiptStore extends MemoryReceiptStore {
  @override
  Future<void> deleteAll() async => throw StateError('busy');
}

void main() {
  late AppDatabase db;
  late int foodId;
  late MemoryReceiptStore store;

  setUp(() async {
    db = openTestDatabase(seed: true);
    foodId = (await db.categoryRepository.getAll()).first.id;
    store = MemoryReceiptStore();
  });
  tearDown(() => db.close());

  Future<int> addTx({String? receiptPath}) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 12000,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: DateTime(2026, 7, 5),
      receiptPath: Value(receiptPath),
    ),
  );

  test('keepReceipt copies once, and never blocks a save', () async {
    final kept = await keepReceipt(store, '/cache/shared.jpg');
    expect(store.files, {kept: '/cache/shared.jpg'});
    // Already in the store: not copied again.
    expect(await keepReceipt(store, kept!), kept);
    expect(store.files, hasLength(1));
    // No store, or a failed copy: the entry is saved without an image.
    expect(await keepReceipt(null, '/cache/shared.jpg'), isNull);
    store.failSaves = true;
    expect(await keepReceipt(store, '/cache/other.jpg'), isNull);
  });

  test('deleteReceiptIfUnused spares an image that is still in use, and '
      'files that are not ours', () async {
    final used = store.put('used.jpg');
    final unused = store.put('unused.jpg');
    store.files['/sdcard/DCIM/photo.jpg'] = 'not ours';
    await addTx(receiptPath: used);

    for (final path in [used, unused, '/sdcard/DCIM/photo.jpg']) {
      await deleteReceiptIfUnused(store, db, path);
    }
    expect(store.files.keys, [used, '/sdcard/DCIM/photo.jpg']);
  });

  test('the start-up sweep deletes orphans and clears paths to images that '
      'are not on this phone', () async {
    final used = store.put('used.jpg');
    store.put('orphan1.jpg');
    store.put('orphan2.jpg');
    final keptId = await addTx(receiptPath: used);
    // A backup made on another phone restores the old phone's path.
    final movedId = await addTx(
      receiptPath: '/data/user/0/old.app/app_flutter/receipts/r1.jpg',
    );
    final before = (await db.transactionRepository.getById(movedId))!;

    expect(await sweepReceipts(store, db), (filesDeleted: 2, pathsCleared: 1));

    expect(store.files.keys, [used]);
    final moved = (await db.transactionRepository.getById(movedId))!;
    expect(moved.receiptPath, isNull);
    expect(moved.updatedAt, before.updatedAt);
    expect((await db.transactionRepository.getById(keptId))!.receiptPath, used);
    // Nothing left to do the second time.
    expect(await sweepReceipts(store, db), (filesDeleted: 0, pathsCleared: 0));
  });

  group('on disk', () {
    late Directory tmp;
    late File source;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('stax_receipts_');
      source = File(p.join(tmp.path, 'shared.png'))..writeAsBytesSync([1, 2]);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('DirectoryReceiptStore saves, lists, owns and deletes', () async {
      final dir = DirectoryReceiptStore(Directory(p.join(tmp.path, 'r')));
      expect(await dir.list(), isEmpty);

      final a = await dir.save(source.path);
      final b = await dir.save(source.path);
      expect(a, isNot(b));
      expect(p.extension(a), '.png');
      expect(File(a).readAsBytesSync(), [1, 2]);
      expect((dir.owns(a), dir.owns(source.path)), (true, false));

      await dir.delete(source.path); // not ours: left alone
      await dir.delete(a);
      expect(source.existsSync(), isTrue);
      expect(await dir.list(), [b]);
    });

    test(
      'Erase all data removes the receipts and safety copy folders',
      () async {
        final receiptsDir = Directory(p.join(tmp.path, 'receipts'));
        final backupsDir = Directory(p.join(tmp.path, 'backups'));
        final receipts = DirectoryReceiptStore(receiptsDir);
        final snapshots = DirectorySnapshotStore(backupsDir);
        await addTx(receiptPath: await receipts.save(source.path));
        await snapshots.write('pre-restore-20261128-154502-123.json', '{}');

        final clean = await eraseEverything(
          db: db,
          openReceipts: () async => receipts,
          openSnapshots: () async => snapshots,
        );

        expect(clean, isTrue);
        expect(receiptsDir.existsSync(), isFalse, reason: 'receipts/ survived');
        expect(backupsDir.existsSync(), isFalse, reason: 'backups/ survived');
        expect(await db.transactionRepository.getAll(), isEmpty);
        expect(source.existsSync(), isTrue); // outside the two folders
      },
    );
  });

  test('Erase: a folder that fails or cannot be opened does not keep the '
      'rows or the other folder, and is reported', () async {
    for (final openReceipts in <Future<ReceiptStore?> Function()>[
      () async => _BrokenReceiptStore(),
      () async => throw StateError('no channel'),
    ]) {
      final snapshots = MemorySnapshotStore();
      await snapshots.write('pre-restore-1.json', '{}');
      // Erase re-seeds the categories, so the id changes each round.
      foodId = (await db.categoryRepository.getAll()).first.id;
      await addTx();

      final clean = await eraseEverything(
        db: db,
        openReceipts: openReceipts,
        openSnapshots: () async => snapshots,
      );

      expect(clean, isFalse);
      expect(snapshots.files, isEmpty);
      expect(await db.transactionRepository.getAll(), isEmpty);
    }
    // No file stores at all (web): still a clean erase.
    expect(
      await eraseEverything(
        db: db,
        openReceipts: () async => null,
        openSnapshots: () async => null,
      ),
      isTrue,
    );
  });
}
