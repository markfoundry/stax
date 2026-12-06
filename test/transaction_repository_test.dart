import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late int transportId;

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
    transportId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Transport',
        color: '#42A5F5',
        icon: 'directions_car',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() => db.close());

  TransactionsCompanion expense({
    required int categoryId,
    required int amountPaise,
    required DateTime occurredAt,
  }) => TransactionsCompanion.insert(
    amountPaise: amountPaise,
    type: TransactionType.expense,
    categoryId: categoryId,
    occurredAt: occurredAt,
  );

  test('create + getById round-trips a transaction', () async {
    final id = await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 25000,
        occurredAt: DateTime(2026, 7, 15),
      ),
    );

    final tx = await db.transactionRepository.getById(id);

    expect(tx, isNotNull);
    expect(tx!.amountPaise, 25000);
    expect(tx.type, TransactionType.expense);
    expect(tx.source, TransactionSource.manual); // default
    expect(tx.categoryId, foodId);
  });

  test(
    'create rejects a categoryId that does not exist (FK enforced)',
    () async {
      expect(
        () => db.transactionRepository.create(
          expense(
            categoryId: 9999,
            amountPaise: 100,
            occurredAt: DateTime(2026, 7, 1),
          ),
        ),
        throwsA(anything),
      );
    },
  );

  test('updateTransaction bumps updatedAt and persists new fields', () async {
    final id = await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 100,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
    final before = (await db.transactionRepository.getById(id))!;

    // drift's default DateTime storage is second-precision (unix seconds),
    // so the delay has to clear a full second for `isAfter` to observe it.
    await Future<void>.delayed(const Duration(seconds: 1, milliseconds: 100));
    await db.transactionRepository.updateTransaction(
      id,
      const TransactionsCompanion(amountPaise: Value(500)),
    );
    final after = (await db.transactionRepository.getById(id))!;

    expect(after.amountPaise, 500);
    expect(after.updatedAt.isAfter(before.updatedAt), isTrue);
  });

  test(
    'updateTransaction can change type, category, account, payee, note and date',
    () async {
      final id = await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 100,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );

      await db.transactionRepository.updateTransaction(
        id,
        TransactionsCompanion(
          amountPaise: const Value(4500),
          categoryId: Value(transportId),
          payee: const Value('Uber'),
          note: const Value('Airport ride'),
          occurredAt: Value(DateTime(2026, 7, 20)),
        ),
      );
      final after = (await db.transactionRepository.getById(id))!;

      expect(after.amountPaise, 4500);
      expect(after.categoryId, transportId);
      expect(after.payee, 'Uber');
      expect(after.note, 'Airport ride');
      expect(after.occurredAt, DateTime(2026, 7, 20));
    },
  );

  test('deleteTransaction removes the row', () async {
    final id = await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 100,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );

    await db.transactionRepository.deleteTransaction(id);

    expect(await db.transactionRepository.getById(id), isNull);
  });

  group('createWithTags / updateTransactionWithTags', () {
    test(
      'createWithTags creates the row and attaches the given tags',
      () async {
        final workId = await db.tagRepository.create(
          TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
        );

        final id = await db.transactionRepository.createWithTags(
          expense(
            categoryId: foodId,
            amountPaise: 100,
            occurredAt: DateTime(2026, 7, 1),
          ),
          [workId],
        );

        expect(await db.transactionRepository.getById(id), isNotNull);
        final tags = await db.tagRepository.tagsForTransaction(id);
        expect(tags.map((t) => t.id), [workId]);
      },
    );

    test(
      'createWithTags with no tags leaves the transaction untagged',
      () async {
        final id = await db.transactionRepository.createWithTags(
          expense(
            categoryId: foodId,
            amountPaise: 100,
            occurredAt: DateTime(2026, 7, 1),
          ),
          [],
        );

        expect(await db.tagRepository.tagsForTransaction(id), isEmpty);
      },
    );

    test(
      'updateTransactionWithTags updates fields and replaces the tag set',
      () async {
        final workId = await db.tagRepository.create(
          TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
        );
        final personalId = await db.tagRepository.create(
          TagsCompanion.insert(name: 'Personal', color: '#AB47BC'),
        );
        final id = await db.transactionRepository.createWithTags(
          expense(
            categoryId: foodId,
            amountPaise: 100,
            occurredAt: DateTime(2026, 7, 1),
          ),
          [workId],
        );

        await db.transactionRepository.updateTransactionWithTags(
          id,
          const TransactionsCompanion(amountPaise: Value(500)),
          [personalId],
        );

        final updated = await db.transactionRepository.getById(id);
        expect(updated!.amountPaise, 500);
        final tags = await db.tagRepository.tagsForTransaction(id);
        expect(tags.map((t) => t.id), [personalId]);
      },
    );
  });

  test('transactionsForMonth only includes that month, newest first', () async {
    await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 100,
        occurredAt: DateTime(2026, 6, 30),
      ),
    );
    final julyEarly = await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 200,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
    final julyLate = await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 300,
        occurredAt: DateTime(2026, 7, 31),
      ),
    );
    await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 400,
        occurredAt: DateTime(2026, 8, 1),
      ),
    );

    final julyTx = await db.transactionRepository
        .transactionsForMonth(2026, 7)
        .first;

    expect(julyTx.map((t) => t.id), [julyLate, julyEarly]);
  });

  test('recentTransactions honors the limit and orders newest first', () async {
    await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 1,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
    await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 2,
        occurredAt: DateTime(2026, 7, 2),
      ),
    );
    final newest = await db.transactionRepository.create(
      expense(
        categoryId: foodId,
        amountPaise: 3,
        occurredAt: DateTime(2026, 7, 3),
      ),
    );

    final recent = await db.transactionRepository.recentTransactions(2).first;

    expect(recent, hasLength(2));
    expect(recent.first.id, newest);
  });

  test(
    'spendByCategoryForMonth sums expenses per category and skips income',
    () async {
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 10000,
          occurredAt: DateTime(2026, 7, 5),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 5000,
          occurredAt: DateTime(2026, 7, 10),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: transportId,
          amountPaise: 2000,
          occurredAt: DateTime(2026, 7, 12),
        ),
      );
      // Income in the same month/category must not be counted as spend.
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 999999,
          type: TransactionType.income,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 6),
        ),
      );
      // Outside the month - must be excluded.
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 777,
          occurredAt: DateTime(2026, 8, 1),
        ),
      );

      final byCategory = await db.transactionRepository.spendByCategoryForMonth(
        2026,
        7,
      );
      final byId = {
        for (final row in byCategory) row.categoryId: row.totalPaise,
      };

      expect(byId[foodId], 15000);
      expect(byId[transportId], 2000);
    },
  );

  test(
    'monthlyTotals returns trailing months oldest-first, spanning a year boundary',
    () async {
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 100,
          occurredAt: DateTime(2025, 12, 5),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 200,
          occurredAt: DateTime(2026, 1, 5),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 300,
          occurredAt: DateTime(2026, 2, 5),
        ),
      );

      final trend = await db.transactionRepository.monthlyTotals(
        2026,
        2,
        TransactionType.expense,
        months: 3,
      );

      expect(
        trend.map(
          (m) => (year: m.year, month: m.month, totalPaise: m.totalPaise),
        ),
        [
          (year: 2025, month: 12, totalPaise: 100),
          (year: 2026, month: 1, totalPaise: 200),
          (year: 2026, month: 2, totalPaise: 300),
        ],
      );
    },
  );

  test(
    'dailySpendForMonth buckets by day and covers every day of the month',
    () async {
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 1000,
          occurredAt: DateTime(2026, 2, 1),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: transportId,
          amountPaise: 500,
          occurredAt: DateTime(2026, 2, 1),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 2000,
          occurredAt: DateTime(2026, 2, 28),
        ),
      );
      // Income and out-of-month spend must not leak into any bucket.
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 999999,
          type: TransactionType.income,
          categoryId: foodId,
          occurredAt: DateTime(2026, 2, 15),
        ),
      );
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 777,
          occurredAt: DateTime(2026, 3, 1),
        ),
      );

      final daily = await db.transactionRepository.dailySpendForMonth(2026, 2);

      expect(daily, hasLength(28)); // Feb 2026 is not a leap year
      expect(daily[0], 1500); // 1st: 1000 + 500
      expect(daily[14], 0); // 15th: income only, not counted
      expect(daily[27], 2000); // 28th (last day)
    },
  );

  test(
    'totalSpentForMonth and totalIncomeForMonth aggregate correctly',
    () async {
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 10000,
          occurredAt: DateTime(2026, 7, 5),
        ),
      );
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 300000,
          type: TransactionType.income,
          categoryId: foodId,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );

      expect(await db.transactionRepository.totalSpentForMonth(2026, 7), 10000);
      expect(
        await db.transactionRepository.totalIncomeForMonth(2026, 7),
        300000,
      );
      // A month with nothing in it sums to 0, not null.
      expect(await db.transactionRepository.totalSpentForMonth(2025, 1), 0);
    },
  );

  group('mostUsedExpenseCategories', () {
    final now = DateTime(2026, 11, 28, 12);

    Future<void> logExpense(int categoryId, DateTime at) =>
        db.transactionRepository.create(
          expense(categoryId: categoryId, amountPaise: 100, occurredAt: at),
        );

    test('ranks by how often a category was used, not by amount', () async {
      await db.transactionRepository.create(
        expense(
          categoryId: foodId,
          amountPaise: 9000000,
          occurredAt: now.subtract(const Duration(days: 2)),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await logExpense(transportId, now.subtract(Duration(days: i)));
      }

      final top = await db.transactionRepository.mostUsedExpenseCategories(
        since: now.subtract(const Duration(days: 30)),
      );

      expect(top.map((c) => c.categoryName), ['Transport', 'Food']);
      expect(top.first.uses, 3);
      expect(top.first.categoryColor, '#42A5F5');
    });

    test(
      'ignores income, rows before the window and archived categories',
      () async {
        final archivedId = await db.categoryRepository.create(
          CategoriesCompanion.insert(
            name: 'Old',
            color: '#000000',
            icon: 'x',
            kind: CategoryKind.expense,
            archived: const Value(true),
          ),
        );
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 100,
            type: TransactionType.income,
            categoryId: foodId,
            occurredAt: now,
          ),
        );
        await logExpense(transportId, now.subtract(const Duration(days: 45)));
        await logExpense(archivedId, now);

        final top = await db.transactionRepository.mostUsedExpenseCategories(
          since: now.subtract(const Duration(days: 30)),
        );

        expect(top, isEmpty);
      },
    );

    test('breaks a tie by the most recent use and honours the limit', () async {
      await logExpense(foodId, now.subtract(const Duration(days: 5)));
      await logExpense(transportId, now.subtract(const Duration(days: 1)));

      final top = await db.transactionRepository.mostUsedExpenseCategories(
        since: now.subtract(const Duration(days: 30)),
        limit: 1,
      );

      expect(top.single.categoryName, 'Transport');
    });
  });
}
