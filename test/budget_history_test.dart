import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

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

  Future<void> spend(
    int paise,
    DateTime at, {
    int? categoryId,
    TransactionType type = TransactionType.expense,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: type,
      categoryId: categoryId ?? foodId,
      occurredAt: at,
    ),
  );

  Future<List<BudgetVsSpent>> month(int y, int m) =>
      db.budgetRepository.budgetVsSpentForMonth(y, m);

  Future<void> setBudget(int y, int m, int paise, {int? categoryId}) =>
      db.budgetRepository.setForMonth(
        categoryId: categoryId,
        year: y,
        month: m,
        amountPaise: paise,
      );

  Future<void> removeBudget(int y, int m, {int? categoryId}) => db
      .budgetRepository
      .removeForMonth(categoryId: categoryId, year: y, month: m);

  group('editing never rewrites a past month', () {
    test('a November edit of an overall budget set in September', () async {
      await setBudget(2026, 9, 3000000);
      await setBudget(2026, 11, 4000000);

      expect((await month(2026, 9)).single.budgetedPaise, 3000000);
      expect((await month(2026, 10)).single.budgetedPaise, 3000000);
      expect((await month(2026, 11)).single.budgetedPaise, 4000000);
      expect((await month(2026, 12)).single.budgetedPaise, 4000000);
    });

    test('editing twice in the same month updates one row', () async {
      await setBudget(2026, 11, 4000000);
      await setBudget(2026, 11, 4500000);
      expect(await db.budgetRepository.getAll(), hasLength(1));
      expect((await month(2026, 11)).single.budgetedPaise, 4500000);
    });
  });

  group('deleting never rewrites a past month', () {
    test(
      'removing a carried-forward budget leaves its own months alone',
      () async {
        await setBudget(2026, 9, 3000000);

        await removeBudget(2026, 11);

        expect((await month(2026, 9)).single.budgetedPaise, 3000000);
        expect((await month(2026, 10)).single.budgetedPaise, 3000000);
        expect(await month(2026, 11), isEmpty);
        expect(
          await month(2026, 12),
          isEmpty,
          reason: 'stays removed going on',
        );
      },
    );

    test('a budget can be set again after it was removed', () async {
      await setBudget(2026, 9, 3000000);
      await removeBudget(2026, 11);
      await setBudget(2026, 11, 3500000);

      expect((await month(2026, 10)).single.budgetedPaise, 3000000);
      expect((await month(2026, 11)).single.budgetedPaise, 3500000);
      expect(await db.budgetRepository.getAll(), hasLength(2));
    });

    test(
      'removing a budget stamped this month with no history leaves no row',
      () async {
        await setBudget(2026, 11, 3000000);
        await removeBudget(2026, 11);
        expect(await db.budgetRepository.getAll(), isEmpty);
      },
    );

    test(
      'removing this month\'s override falls back to nothing, not to September',
      () async {
        await setBudget(2026, 9, 3000000);
        await setBudget(2026, 11, 4000000);
        await removeBudget(2026, 11);

        expect((await month(2026, 10)).single.budgetedPaise, 3000000);
        expect(await month(2026, 11), isEmpty);
      },
    );

    test('a per-category removal does not touch the overall budget', () async {
      await setBudget(2026, 9, 3000000);
      await setBudget(2026, 9, 800000, categoryId: foodId);
      await removeBudget(2026, 11, categoryId: foodId);

      final november = await month(2026, 11);
      expect(november.single.categoryId, isNull);
      expect((await month(2026, 10)), hasLength(2));
    });

    test('a removed budget never alerts or counts as a zero cap', () async {
      await setBudget(2026, 9, 3000000);
      await removeBudget(2026, 11);
      await spend(100, DateTime(2026, 11, 5));
      expect(await month(2026, 11), isEmpty);
    });
  });

  group('one overall budget per month', () {
    test('two saves at once leave a single row', () async {
      await Future.wait([
        setBudget(2026, 11, 3000000),
        setBudget(2026, 11, 3200000),
      ]);
      final rows = await db.budgetRepository.getAll();
      expect(rows, hasLength(1));
      expect(rows.single.categoryId, isNull);
    });

    test(
      'legacy duplicate overall rows resolve to the newest, and saving heals them',
      () async {
        for (final paise in [1000000, 2000000]) {
          await db.budgetRepository.create(
            BudgetsCompanion.insert(
              amountPaise: paise,
              periodStart: DateTime(2026, 11),
            ),
          );
        }
        final shown = await month(2026, 11);
        expect(shown, hasLength(1));
        expect(shown.single.budgetedPaise, 2000000);

        await setBudget(2026, 11, 2500000);
        expect(await db.budgetRepository.getAll(), hasLength(1));
        expect((await month(2026, 11)).single.budgetedPaise, 2500000);
      },
    );
  });

  group('month edges for budget vs spent', () {
    setUp(() async {
      await setBudget(2026, 10, 1000000);
      await setBudget(2026, 10, 400000, categoryId: foodId);
    });

    test('the first instant of a month belongs to the new month', () async {
      await spend(10000, DateTime(2026, 11));
      expect((await month(2026, 10)).first.spentPaise, 0);
      final november = await month(2026, 11);
      expect(
        november.firstWhere((b) => b.categoryId == null).spentPaise,
        10000,
      );
      expect(
        november.firstWhere((b) => b.categoryId == foodId).spentPaise,
        10000,
      );
    });

    test('the last second of a month still belongs to it', () async {
      await spend(10000, DateTime(2026, 10, 31, 23, 59, 59));
      final october = await month(2026, 10);
      expect(october.firstWhere((b) => b.categoryId == null).spentPaise, 10000);
      expect((await month(2026, 11)).first.spentPaise, 0);
    });

    test('Dec 31 23:59:59 and Jan 1 00:00:00 split across the year', () async {
      await spend(7000, DateTime(2026, 12, 31, 23, 59, 59));
      await spend(3000, DateTime(2027, 1));
      final december = await month(2026, 12);
      final january = await month(2027, 1);
      expect(december.firstWhere((b) => b.categoryId == null).spentPaise, 7000);
      expect(january.firstWhere((b) => b.categoryId == null).spentPaise, 3000);
    });

    test('29 Feb counts in a leap February and not in March', () async {
      await spend(5000, DateTime(2028, 2, 29, 23, 59, 59));
      await spend(1000, DateTime(2028, 3, 1));
      expect((await month(2028, 2)).first.spentPaise, 5000);
      expect((await month(2028, 3)).first.spentPaise, 1000);
    });

    test(
      'income and other categories never count against a category budget',
      () async {
        await spend(9000, DateTime(2026, 11, 3), type: TransactionType.income);
        await spend(4000, DateTime(2026, 11, 3), categoryId: transportId);
        final november = await month(2026, 11);
        expect(
          november.firstWhere((b) => b.categoryId == foodId).spentPaise,
          0,
        );
        expect(
          november.firstWhere((b) => b.categoryId == null).spentPaise,
          4000,
        );
      },
    );

    test('a budget made mid-month still measures the whole month', () async {
      await spend(20000, DateTime(2026, 12, 2));
      await setBudget(2026, 12, 900000);
      await spend(30000, DateTime(2026, 12, 20));
      final december = await month(2026, 12);
      expect(
        december.firstWhere((b) => b.categoryId == null).spentPaise,
        50000,
      );
    });
  });

  group('deleting a category with budgets', () {
    test(
      'a removal marker does not zero the fallback category\'s own budget',
      () async {
        final otherId = await db.categoryRepository.create(
          CategoriesCompanion.insert(
            name: 'Other',
            color: '#9E9E9E',
            icon: 'more_horiz',
            kind: CategoryKind.both,
          ),
        );
        await setBudget(2026, 9, 500000, categoryId: otherId);
        await setBudget(2026, 9, 800000, categoryId: foodId);
        await removeBudget(2026, 11, categoryId: foodId);

        await db.categoryRepository.deleteCategoryReassigningTo(
          foodId,
          otherId,
        );

        final november = await month(2026, 11);
        expect(november.single.categoryId, otherId);
        expect(november.single.budgetedPaise, 500000);
      },
    );
  });

  test('budgetForMonth still finds the exact-month row', () async {
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: Value(foodId),
        amountPaise: 100,
        periodStart: DateTime(2026, 11),
      ),
    );
    expect(
      await db.budgetRepository.budgetForMonth(
        categoryId: foodId,
        year: 2026,
        month: 11,
      ),
      isNotNull,
    );
  });
}
