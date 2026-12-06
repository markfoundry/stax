// Receipt images: copied only when an entry is saved, deleted with the
// entry and by Erase all data, and tidied at start. The rules run against
// an in-memory folder (memory_receipt_store.dart); the real directory store
// and the Erase wipe run against a temporary directory.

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

  setUp(() async {
    db = openTestDatabase(seed: true);
    foodId = (await db.categoryRepository.getAll()).first.id;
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

  group('keepReceipt', () {
    test('copies a shared file into the store', () async {
      final store = MemoryReceiptStore();
      final kept = await keepReceipt(store, '/cache/shared.jpg');
      expect(store.owns(kept!), isTrue);
      expect(store.files, {kept: '/cache/shared.jpg'});
    });

    test('a path already in the store is not copied again', () async {
      final store = MemoryReceiptStore();
      final existing = store.put('a.jpg');
      expect(await keepReceipt(store, existing), existing);
      expect(store.files, hasLength(1));
    });

    test(
      'no store, or a failed copy, saves the entry without an image',
      () async {
        expect(await keepReceipt(null, '/cache/shared.jpg'), isNull);
        final store = MemoryReceiptStore()..failSaves = true;
        expect(await keepReceipt(store, '/cache/shared.jpg'), isNull);
        expect(store.files, isEmpty);
      },
    );
  });

  group('deleteReceiptIfUnused', () {
    test('deletes the image once no transaction points at it', () async {
      final store = MemoryReceiptStore();
      final path = store.put('a.jpg');
      await deleteReceiptIfUnused(store, db, path);
      expect(store.files, isEmpty);
    });

    test(
      'keeps an image a transaction still uses (an undone delete)',
      () async {
        final store = MemoryReceiptStore();
        final path = store.put('a.jpg');
        await addTx(receiptPath: path);
        await deleteReceiptIfUnused(store, db, path);
        expect(store.files.keys, [path]);
      },
    );

    test('never touches a file outside the store', () async {
      final store = MemoryReceiptStore();
      store.files['/sdcard/DCIM/photo.jpg'] = 'not ours';
      await deleteReceiptIfUnused(store, db, '/sdcard/DCIM/photo.jpg');
      expect(store.files, hasLength(1));
    });
  });

  group('sweepReceipts', () {
    test('deletes orphans, keeps images in use', () async {
      final store = MemoryReceiptStore();
      final used = store.put('used.jpg');
      store.put('orphan1.jpg');
      store.put('orphan2.jpg');
      await addTx(receiptPath: used);

      final result = await sweepReceipts(store, db);

      expect(result, (filesDeleted: 2, pathsCleared: 0));
      expect(store.files.keys, [used]);
    });

    test('clears a path whose image is not on this phone', () async {
      // A backup made on another phone restores the old phone's path.
      final store = MemoryReceiptStore();
      final id = await addTx(
        receiptPath: '/data/user/0/old.app/app_flutter/receipts/r1.jpg',
      );
      final keptId = await addTx(receiptPath: store.put('here.jpg'));
      final before = await db.transactionRepository.getById(id);

      final result = await sweepReceipts(store, db);

      expect(result, (filesDeleted: 0, pathsCleared: 1));
      final after = await db.transactionRepository.getById(id);
      expect(after!.receiptPath, isNull);
      expect(after.amountPaise, before!.amountPaise);
      expect(after.updatedAt, before.updatedAt);
      expect(
        (await db.transactionRepository.getById(keptId))!.receiptPath,
        '${MemoryReceiptStore.root}/here.jpg',
      );
    });

    test('an empty store and no receipts is a no-op', () async {
      await addTx();
      expect(await sweepReceipts(MemoryReceiptStore(), db), (
        filesDeleted: 0,
        pathsCleared: 0,
      ));
    });
  });

  group('on disk', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('stax_receipts_'));
    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('DirectoryReceiptStore saves, lists, owns and deletes', () async {
      final source = File(p.join(tmp.path, 'cache', 'shared.png'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      final store = DirectoryReceiptStore(
        Directory(p.join(tmp.path, 'receipts')),
      );
      expect(await store.list(), isEmpty);

      final a = await store.save(source.path);
      final b = await store.save(source.path);
      expect(a, isNot(b));
      expect(p.extension(a), '.png');
      expect(File(a).readAsBytesSync(), [1, 2, 3]);
      expect(store.owns(a), isTrue);
      expect(store.owns(source.path), isFalse);
      expect((await store.list()).toSet(), {a, b});

      // Not ours: left alone.
      await store.delete(source.path);
      expect(source.existsSync(), isTrue);

      await store.delete(a);
      expect(await store.list(), [b]);
    });

    test(
      'Erase all data removes the receipts and safety copy folders',
      () async {
        final receiptsDir = Directory(p.join(tmp.path, 'receipts'));
        final backupsDir = Directory(p.join(tmp.path, 'backups'));
        final source = File(p.join(tmp.path, 'shared.jpg'))
          ..writeAsBytesSync([9]);
        final receipts = DirectoryReceiptStore(receiptsDir);
        final snapshots = DirectorySnapshotStore(backupsDir);
        await addTx(receiptPath: await receipts.save(source.path));
        await snapshots.write(
          'pre-restore-20261128-154502-123.json',
          '{"all": 1}',
        );
        await snapshots.write(
          'pre-restore-20261129-154502-123.json',
          '{"all": 2}',
        );
        expect(receiptsDir.listSync(), hasLength(1));
        expect(backupsDir.listSync(), hasLength(2));

        final clean = await eraseEverything(
          db: db,
          openReceipts: () async => receipts,
          openSnapshots: () async => snapshots,
        );

        expect(clean, isTrue);
        expect(receiptsDir.existsSync(), isFalse, reason: 'receipts/ survived');
        expect(backupsDir.existsSync(), isFalse, reason: 'backups/ survived');
        expect(await db.transactionRepository.getAll(), isEmpty);
        // Outside the two folders nothing is touched.
        expect(source.existsSync(), isTrue);
      },
    );
  });

  test(
    'Erase: one folder failing does not keep the other, and is reported',
    () async {
      final receipts = _BrokenReceiptStore()..put('a.jpg');
      final snapshots = MemorySnapshotStore();
      await snapshots.write('pre-restore-1.json', '{}');
      await addTx();

      final clean = await eraseEverything(
        db: db,
        openReceipts: () async => receipts,
        openSnapshots: () async => snapshots,
      );

      expect(clean, isFalse);
      expect(snapshots.files, isEmpty);
      expect(await db.transactionRepository.getAll(), isEmpty);
    },
  );

  test(
    'Erase: a store that cannot even be opened still erases the rows',
    () async {
      await addTx();
      final snapshots = MemorySnapshotStore();
      await snapshots.write('pre-restore-1.json', '{}');
      final clean = await eraseEverything(
        db: db,
        openReceipts: () async => throw StateError('no channel'),
        openSnapshots: () async => snapshots,
      );
      expect(clean, isFalse);
      expect(await db.transactionRepository.getAll(), isEmpty);
      expect(snapshots.files, isEmpty);
    },
  );

  test('Erase works with no file stores at all (web)', () async {
    await addTx();
    expect(
      await eraseEverything(
        db: db,
        openReceipts: () async => null,
        openSnapshots: () async => null,
      ),
      isTrue,
    );
    expect(await db.transactionRepository.getAll(), isEmpty);
  });
}
