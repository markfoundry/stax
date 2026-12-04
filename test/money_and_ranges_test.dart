import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/ui/screens/transactions/transaction_filters.dart';
import 'package:stax/ui/utils/formatters.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late int travelId;
  late int salaryId;

  setUp(() async {
    db = openTestDatabase();
    Future<int> category(String name, CategoryKind kind) =>
        db.categoryRepository.create(
          CategoriesCompanion.insert(
            name: name,
            color: '#FF7043',
            icon: 'circle',
            kind: kind,
          ),
        );
    foodId = await category('Food', CategoryKind.expense);
    travelId = await category('Travel', CategoryKind.expense);
    salaryId = await category('Salary', CategoryKind.income);
  });

  tearDown(() => db.close());

  Future<int> add(
    int paise,
    DateTime at, {
    int? categoryId,
    TransactionType type = TransactionType.expense,
    int? accountId,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: type,
      categoryId:
          categoryId ?? (type == TransactionType.income ? salaryId : foodId),
      occurredAt: at,
      accountId: Value(accountId),
    ),
  );

  group('month ranges are [start, next start)', () {
    test(
      'first and last instants of a month fall in it, the next instant does not',
      () async {
        final first = await add(1, DateTime(2026, 11));
        final last = await add(2, DateTime(2026, 11, 30, 23, 59, 59));
        final next = await add(4, DateTime(2026, 12));
        final before = await add(8, DateTime(2026, 10, 31, 23, 59, 59));

        final nov = await db.transactionRepository
            .transactionsForMonth(2026, 11)
            .first;
        expect(nov.map((t) => t.id).toSet(), {first, last});
        expect(await db.transactionRepository.totalSpentForMonth(2026, 11), 3);
        expect(await db.transactionRepository.totalSpentForMonth(2026, 12), 4);
        expect(await db.transactionRepository.totalSpentForMonth(2026, 10), 8);
        expect(next, isNot(first));
        expect(before, isNot(last));
      },
    );

    test('the calendar buckets a day at its own midnight', () async {
      await add(100, DateTime(2026, 11, 14, 23, 59, 59));
      await add(200, DateTime(2026, 11, 15));
      await add(400, DateTime(2026, 11, 30, 23, 59, 59));
      final days = await db.transactionRepository.dailySpendForMonth(2026, 11);
      expect(days, hasLength(30));
      expect(days[13], 100);
      expect(days[14], 200);
      expect(days[29], 400);
      expect(days.fold<int>(0, (a, b) => a + b), 700);
    });

    test(
      'a leap February has 29 buckets and the 29th lands in the last',
      () async {
        await add(300, DateTime(2028, 2, 29, 12));
        final days = await db.transactionRepository.dailySpendForMonth(2028, 2);
        expect(days, hasLength(29));
        expect(days.last, 300);
        expect(
          await db.transactionRepository.dailySpendForMonth(2027, 2),
          hasLength(28),
        );
      },
    );

    test(
      'a six month trend ending in January reaches back into the old year',
      () async {
        await add(10, DateTime(2026, 8, 5));
        await add(20, DateTime(2026, 12, 31, 23, 59, 59));
        await add(30, DateTime(2027, 1));
        final trend = await db.transactionRepository.monthlyTotals(
          2027,
          1,
          TransactionType.expense,
        );
        expect(trend.map((m) => (m.year, m.month)), [
          (2026, 8),
          (2026, 9),
          (2026, 10),
          (2026, 11),
          (2026, 12),
          (2027, 1),
        ]);
        expect(trend.map((m) => m.totalPaise), [10, 0, 0, 0, 20, 30]);
      },
    );

    test(
      'an empty month reads zero everywhere, nothing divides by it',
      () async {
        final repo = db.transactionRepository;
        expect(await repo.totalSpentForMonth(2026, 11), 0);
        expect(await repo.totalIncomeForMonth(2026, 11), 0);
        expect(await repo.spendByCategoryForMonth(2026, 11), isEmpty);
        expect(await repo.dailySpendForMonth(2026, 11), everyElement(0));
      },
    );
  });

  group('the Activity date filter is inclusive of the whole end day', () {
    Transaction row(DateTime at) => Transaction(
      id: 1,
      amountPaise: 100,
      type: TransactionType.expense,
      categoryId: foodId,
      accountId: null,
      payee: null,
      note: null,
      occurredAt: at,
      createdAt: at,
      updatedAt: at,
      source: TransactionSource.manual,
      receiptPath: null,
      recurringRuleId: null,
      excludeFromBudget: false,
    );

    final filters = TransactionFilters(
      dateRange: DateTimeRange(
        start: DateTime(2026, 11, 10),
        end: DateTime(2026, 11, 20),
      ),
    );

    test(
      'start midnight and end 23:59:59 are in, the next midnight and the second before start are out',
      () {
        expect(filters.matches(row(DateTime(2026, 11, 10)), {}), isTrue);
        expect(
          filters.matches(row(DateTime(2026, 11, 20, 23, 59, 59)), {}),
          isTrue,
        );
        expect(filters.matches(row(DateTime(2026, 11, 21)), {}), isFalse);
        expect(
          filters.matches(row(DateTime(2026, 11, 9, 23, 59, 59)), {}),
          isFalse,
        );
      },
    );

    test('a range ending on a month or year end works', () {
      final yearEnd = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 12, 25),
          end: DateTime(2026, 12, 31),
        ),
      );
      expect(
        yearEnd.matches(row(DateTime(2026, 12, 31, 23, 59, 59)), {}),
        isTrue,
      );
      expect(yearEnd.matches(row(DateTime(2027, 1)), {}), isFalse);
    });
  });

  group('money stays consistent when rows change', () {
    test('income never counts as spend and expense never as income', () async {
      await add(5000, DateTime(2026, 11, 2));
      await add(90000, DateTime(2026, 11, 1), type: TransactionType.income);
      final repo = db.transactionRepository;
      expect(await repo.totalSpentForMonth(2026, 11), 5000);
      expect(await repo.totalIncomeForMonth(2026, 11), 90000);
    });

    test('an income-only month has no spend and no category split', () async {
      await add(90000, DateTime(2026, 11, 1), type: TransactionType.income);
      final repo = db.transactionRepository;
      expect(await repo.totalSpentForMonth(2026, 11), 0);
      expect(await repo.spendByCategoryForMonth(2026, 11), isEmpty);
    });

    test(
      'flipping a row from expense to income moves it between the totals',
      () async {
        final id = await add(7000, DateTime(2026, 11, 2));
        await db.transactionRepository.updateTransaction(
          id,
          TransactionsCompanion(
            type: const Value(TransactionType.income),
            categoryId: Value(salaryId),
          ),
        );
        final repo = db.transactionRepository;
        expect(await repo.totalSpentForMonth(2026, 11), 0);
        expect(await repo.totalIncomeForMonth(2026, 11), 7000);
        expect(await repo.spendByCategoryForMonth(2026, 11), isEmpty);
      },
    );

    test(
      'moving a row to another category and another month follows it',
      () async {
        final id = await add(7000, DateTime(2026, 11, 30, 23, 59));
        await db.transactionRepository.updateTransaction(
          id,
          TransactionsCompanion(
            categoryId: Value(travelId),
            occurredAt: Value(DateTime(2026, 12, 1)),
          ),
        );
        final repo = db.transactionRepository;
        expect(await repo.totalSpentForMonth(2026, 11), 0);
        final december = await repo.spendByCategoryForMonth(2026, 12);
        expect(december.single.categoryId, travelId);
        expect(december.single.totalPaise, 7000);
      },
    );

    test('category totals add up to the month total to the paisa', () async {
      for (var i = 1; i <= 40; i++) {
        await add(
          i * 337 + 11,
          DateTime(2026, 11, 1 + i % 28, i % 24),
          categoryId: i.isEven ? foodId : travelId,
        );
      }
      final repo = db.transactionRepository;
      final split = await repo.spendByCategoryForMonth(2026, 11);
      final total = await repo.totalSpentForMonth(2026, 11);
      expect(split.fold<int>(0, (a, c) => a + c.totalPaise), total);
      final days = await repo.dailySpendForMonth(2026, 11);
      expect(days.fold<int>(0, (a, b) => a + b), total);
    });

    test('percentages round from integers and an empty whole is 0', () {
      expect(pctOf(1, 3), 33);
      expect(pctOf(2, 3), 67);
      expect(pctOf(5, 0), 0);
      expect(pctOf(0, 100), 0);
    });
  });

  group('deleting things that rows point at', () {
    test(
      'deleting an account keeps its transactions, now unassigned',
      () async {
        final accountId = await db.accountRepository.create(
          AccountsCompanion.insert(
            name: 'Card',
            type: 'card',
            color: '#000000',
          ),
        );
        final id = await add(900, DateTime(2026, 11, 3), accountId: accountId);
        await db.accountRepository.deleteAccount(accountId);
        final row = await db.transactionRepository.getById(id);
        expect(row, isNotNull);
        expect(row!.accountId, isNull);
        expect(
          await db.transactionRepository.totalSpentForMonth(2026, 11),
          900,
        );
      },
    );

    test(
      'deleting a category with spend moves the spend, never drops it',
      () async {
        final otherId = await db.categoryRepository.create(
          CategoriesCompanion.insert(
            name: 'Other',
            color: '#9E9E9E',
            icon: 'more_horiz',
            kind: CategoryKind.both,
          ),
        );
        await add(900, DateTime(2026, 11, 3), categoryId: travelId);
        await db.categoryRepository.deleteCategoryReassigningTo(
          travelId,
          otherId,
        );
        final split = await db.transactionRepository.spendByCategoryForMonth(
          2026,
          11,
        );
        expect(split.single.categoryId, otherId);
        expect(split.single.totalPaise, 900);
      },
    );

    test('a category still holding rows cannot be dropped bare', () async {
      await add(900, DateTime(2026, 11, 3), categoryId: travelId);
      await expectLater(
        db.categoryRepository.deleteCategory(travelId),
        throwsA(anything),
      );
      expect(await db.transactionRepository.totalSpentForMonth(2026, 11), 900);
    });

    test(
      'deleting a transaction clears its tag links, deleting a tag keeps the transaction',
      () async {
        final tagId = await db.tagRepository.create(
          TagsCompanion.insert(name: 'trip', color: '#123456'),
        );
        final id = await db.transactionRepository.createWithTags(
          TransactionsCompanion.insert(
            amountPaise: 100,
            type: TransactionType.expense,
            categoryId: foodId,
            occurredAt: DateTime(2026, 11, 3),
          ),
          [tagId],
        );
        await db.tagRepository.deleteTag(tagId);
        expect(await db.transactionRepository.getById(id), isNotNull);

        final tag2 = await db.tagRepository.create(
          TagsCompanion.insert(name: 'food', color: '#654321'),
        );
        await db.tagRepository.setTagsForTransaction(id, [tag2]);
        await db.transactionRepository.deleteTransaction(id);
        expect(await db.tagRepository.watchAllLinks().first, isEmpty);
      },
    );
  });
}
