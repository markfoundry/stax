import 'package:drift/drift.dart';

import '../app_database.dart';
import '../enums.dart';
import '../models/query_results.dart';
import '../tables.dart';
import '../utils/month_range.dart';

part 'budget_repository.g.dart';

typedef _MonthRange = ({DateTime start, DateTime endExclusive});

@DriftAccessor(tables: [Budgets, Categories, Transactions])
class BudgetRepository extends DatabaseAccessor<AppDatabase>
    with _$BudgetRepositoryMixin {
  BudgetRepository(super.db);

  Future<int> create(BudgetsCompanion entry) => into(budgets).insert(entry);

  Future<Budget?> getById(int id) =>
      (select(budgets)..where((b) => b.id.equals(id))).getSingleOrNull();

  Future<List<Budget>> getAll() => select(budgets).get();

  Stream<List<Budget>> watchAll() => select(budgets).watch();

  Future<int> updateBudget(int id, BudgetsCompanion entry) =>
      (update(budgets)..where((b) => b.id.equals(id))).write(entry);

  Future<int> deleteBudget(int id) =>
      (delete(budgets)..where((b) => b.id.equals(id))).go();

  /// Every monthly budget in effect for [year]-[month], joined with how
  /// much was actually spent against it (overall budget = every expense
  /// that month; a per-category budget = expenses in that category that
  /// month). Backs the Budgets screen.
  ///
  /// A monthly budget CARRIES FORWARD: it stays in effect for every month
  /// from its `periodStart` onward until a newer budget for the same
  /// category supersedes it. Matching used to be `periodStart == the 1st of
  /// this month`, which meant every budget silently vanished on the 1st and
  /// had to be re-created by hand each month - and, because that equality
  /// compared absolute instants, a budget could also disappear simply
  /// because the device's timezone changed after it was created.
  ///
  /// "In effect" is anything starting before the end of this month, so a
  /// budget created for a future month correctly doesn't apply yet, and one
  /// whose stored instant drifted a few hours inside its own month still
  /// counts.
  Future<List<BudgetVsSpent>> budgetVsSpentForMonth(int year, int month) async {
    final range = monthRange(year, month);

    final candidates =
        await (select(budgets)
              ..where(
                (b) =>
                    b.periodStart.isSmallerThanValue(range.endExclusive) &
                    b.periodType.equalsValue(BudgetPeriodType.monthly),
              )
              ..orderBy([
                (b) => OrderingTerm.desc(b.periodStart),
                (b) => OrderingTerm.desc(b.id),
              ]))
            .get();

    // Ordered newest-first, so the first row seen for a category is the one
    // in effect. A null categoryId is the "overall" budget and keys itself.
    // A row with no amount is a removal marker (see [removeForMonth]): it
    // wins over older rows and then shows nothing.
    final latestPerCategory = <int?, Budget>{};
    for (final candidate in candidates) {
      latestPerCategory.putIfAbsent(candidate.categoryId, () => candidate);
    }
    final budgetRows = latestPerCategory.values.where((b) => b.amountPaise > 0);

    final results = <BudgetVsSpent>[];
    for (final budget in budgetRows) {
      String? categoryName;
      final categoryId = budget.categoryId;
      if (categoryId != null) {
        final category =
            await (select(
              categories,
            )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
        categoryName = category?.name;
      }

      final totalPaise = transactions.amountPaise.sum();
      final spentQuery =
          selectOnly(transactions)
            ..addColumns([totalPaise])
            ..where(_spendPredicateForBudget(categoryId, range));
      final spentRow = await spentQuery.getSingle();

      results.add(
        BudgetVsSpent(
          budgetId: budget.id,
          categoryId: categoryId,
          categoryName: categoryName,
          budgetedPaise: budget.amountPaise,
          spentPaise: spentRow.read(totalPaise) ?? 0,
        ),
      );
    }
    return results;
  }

  /// The budget row stamped for exactly [year]-[month] and [categoryId]
  /// (null = the overall budget), if one exists.
  ///
  /// Callers use this to decide create-vs-update, which keeps two invariants
  /// that the schema alone can't. First, editing a budget that CARRIED
  /// FORWARD from an earlier month supersedes it with a new row for this
  /// month rather than rewriting what past months were measured against.
  /// Second, it stops duplicate "overall" budgets: the
  /// `{categoryId, periodStart}` unique key can't catch those, because SQL
  /// never treats two NULLs as equal.
  Future<Budget?> budgetForMonth({
    required int? categoryId,
    required int year,
    required int month,
  }) async {
    final rows = await _stampedIn(categoryId, year, month);
    return rows.isEmpty ? null : rows.first;
  }

  /// Makes [amountPaise] the budget for [categoryId] (null = overall) from
  /// [year]-[month] on. The row stamped for exactly this month is updated;
  /// otherwise a new one is added, so a budget carried forward from an
  /// earlier month is superseded rather than rewritten and that month keeps
  /// the cap it was measured against. Look-up and write share one
  /// transaction, and any extra rows for the same month (the unique key
  /// can't stop duplicate overall budgets, since NULLs never compare equal)
  /// are folded away. Returns the id of the row now in effect.
  Future<int> setForMonth({
    required int? categoryId,
    required int year,
    required int month,
    required int amountPaise,
  }) => transaction(() async {
    final rows = await _stampedIn(categoryId, year, month);
    if (rows.isEmpty) {
      return into(budgets).insert(
        BudgetsCompanion.insert(
          categoryId: Value(categoryId),
          amountPaise: amountPaise,
          periodStart: monthRange(year, month).start,
        ),
      );
    }
    final keep = rows.first;
    await updateBudget(
      keep.id,
      BudgetsCompanion(amountPaise: Value(amountPaise)),
    );
    for (final extra in rows.skip(1)) {
      await deleteBudget(extra.id);
    }
    return keep.id;
  });

  /// Ends the budget for [categoryId] (null = overall) from [year]-[month]
  /// on, without touching earlier months. Where an earlier month's budget
  /// would otherwise carry into this one, a zero-amount marker row for this
  /// month stops it; where nothing carries in, the month's own row is simply
  /// deleted.
  Future<void> removeForMonth({
    required int? categoryId,
    required int year,
    required int month,
  }) => transaction(() async {
    final range = monthRange(year, month);
    final stamped = await _stampedIn(categoryId, year, month);

    final earlier =
        await (select(budgets)
              ..where(
                (b) =>
                    b.periodStart.isSmallerThanValue(range.start) &
                    b.periodType.equalsValue(BudgetPeriodType.monthly) &
                    (categoryId == null
                        ? b.categoryId.isNull()
                        : b.categoryId.equals(categoryId)),
              )
              ..orderBy([
                (b) => OrderingTerm.desc(b.periodStart),
                (b) => OrderingTerm.desc(b.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    final carriesIn = earlier != null && earlier.amountPaise > 0;

    if (!carriesIn) {
      for (final row in stamped) {
        await deleteBudget(row.id);
      }
      return;
    }
    if (stamped.isEmpty) {
      await into(budgets).insert(
        BudgetsCompanion.insert(
          categoryId: Value(categoryId),
          amountPaise: 0,
          periodStart: range.start,
        ),
      );
      return;
    }
    await updateBudget(
      stamped.first.id,
      const BudgetsCompanion(amountPaise: Value(0)),
    );
    for (final extra in stamped.skip(1)) {
      await deleteBudget(extra.id);
    }
  });

  /// Rows stamped inside [year]-[month] for [categoryId], newest id first.
  Future<List<Budget>> _stampedIn(int? categoryId, int year, int month) {
    final range = monthRange(year, month);
    return (select(budgets)
          ..where((b) {
            final inPeriod =
                b.periodStart.isBiggerOrEqualValue(range.start) &
                b.periodStart.isSmallerThanValue(range.endExclusive) &
                b.periodType.equalsValue(BudgetPeriodType.monthly);
            return categoryId == null
                ? inPeriod & b.categoryId.isNull()
                : inPeriod & b.categoryId.equals(categoryId);
          })
          ..orderBy([(b) => OrderingTerm.desc(b.id)]))
        .get();
  }

  /// Expense transactions in-range; additionally scoped to [categoryId]
  /// unless it's null (the "overall" budget counts every category).
  Expression<bool> _spendPredicateForBudget(
    int? categoryId,
    _MonthRange range,
  ) {
    // Entries the user kept out of the budget never count toward it.
    final inRange =
        transactions.type.equalsValue(TransactionType.expense) &
        transactions.excludeFromBudget.equals(false) &
        transactions.occurredAt.isBiggerOrEqualValue(range.start) &
        transactions.occurredAt.isSmallerThanValue(range.endExclusive);
    if (categoryId == null) {
      return inRange;
    }
    return inRange & transactions.categoryId.equals(categoryId);
  }
}
