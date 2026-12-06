import 'package:drift/drift.dart';

import '../app_database.dart';
import '../enums.dart';
import '../models/query_results.dart';
import '../tables.dart';
import 'unique_name.dart';

part 'category_repository.g.dart';

@DriftAccessor(tables: [Categories, Transactions, Budgets, RecurringRules])
class CategoryRepository extends DatabaseAccessor<AppDatabase>
    with _$CategoryRepositoryMixin {
  CategoryRepository(super.db);

  Future<int> create(CategoriesCompanion entry) =>
      into(categories).insert(entry);

  Future<Category?> getById(int id) =>
      (select(categories)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<List<Category>> getAll() => (select(
    categories,
  )..orderBy([(c) => OrderingTerm.asc(c.sortOrder)])).get();

  Stream<List<Category>> watchAll() => (select(
    categories,
  )..orderBy([(c) => OrderingTerm.asc(c.sortOrder)])).watch();

  /// Window the Add screen's "Frequent" row counts transactions over.
  static const frequentWindow = Duration(days: 30);

  /// Up to [limit] live categories usable for [type], most used first.
  ///
  /// "Used" is the number of [type] transactions in the [frequentWindow]
  /// before [now]; ties go to the most recent use, then the name. Archived
  /// categories and ones of the wrong kind never appear. Empty when there is
  /// no history. Read-only.
  Stream<List<Category>> watchFrequentCategories(
    TransactionType type, {
    required DateTime now,
    int limit = 3,
  }) {
    final uses = transactions.id.count();
    final lastUsed = transactions.occurredAt.max();
    final kindForType = type == TransactionType.expense
        ? CategoryKind.expense
        : CategoryKind.income;

    final query =
        select(categories).join([
            innerJoin(
              transactions,
              transactions.categoryId.equalsExp(categories.id),
            ),
          ])
          ..addColumns([uses, lastUsed])
          ..where(
            categories.archived.equals(false) &
                categories.kind.isInValues([kindForType, CategoryKind.both]) &
                transactions.type.equalsValue(type) &
                transactions.occurredAt.isBiggerOrEqualValue(
                  now.subtract(frequentWindow),
                ),
          )
          ..groupBy([categories.id]);

    return query.watch().map((rows) {
      final ranked =
          [
            for (final row in rows)
              (
                category: row.readTable(categories),
                uses: row.read(uses) ?? 0,
                lastUsed: row.read(lastUsed),
              ),
          ]..sort((a, b) {
            if (a.uses != b.uses) return b.uses.compareTo(a.uses);
            final byRecency =
                (b.lastUsed ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(
                      a.lastUsed ?? DateTime.fromMillisecondsSinceEpoch(0),
                    );
            if (byRecency != 0) return byRecency;
            return a.category.name.toLowerCase().compareTo(
              b.category.name.toLowerCase(),
            );
          });
      return [for (final entry in ranked.take(limit)) entry.category];
    });
  }

  Future<int> updateCategory(int id, CategoriesCompanion entry) =>
      (update(categories)..where((c) => c.id.equals(id))).write(entry);

  /// [create] that refuses a name another category already uses. The plain
  /// [create] stays unchecked for seeding, CSV import and restore, which must
  /// cope with whatever is already stored.
  Future<int> createUnique(CategoriesCompanion entry) => transaction(() async {
    await _requireFreeName(entry.name.value);
    return create(entry);
  });

  /// [updateCategory] that refuses a *changed* name another category already
  /// uses. Only a real rename is checked, so a legacy duplicate can still be
  /// edited (recoloured, re-iconed) without being forced to rename it first.
  Future<int> updateCategoryUnique(int id, CategoriesCompanion entry) =>
      transaction(() async {
        if (entry.name.present) {
          final current = await getById(id);
          if (current != null &&
              nameKey(entry.name.value) != nameKey(current.name)) {
            await _requireFreeName(entry.name.value);
          }
        }
        return updateCategory(id, entry);
      });

  Future<void> _requireFreeName(String name) async {
    final key = nameKey(name);
    if ((await getAll()).any((c) => nameKey(c.name) == key)) {
      throw DuplicateNameException('category', name.trim());
    }
  }

  /// Low-level delete with no guard - transactions/recurring_rules hold a
  /// restrict-on-delete FK to categories (tables.dart), so this throws if
  /// [id] is still referenced anywhere. Kept for callers that already know
  /// the category is unused (and for the existing round-trip test below);
  /// the UI should go through [deleteCategoryReassigningTo] instead.
  Future<int> deleteCategory(int id) =>
      (delete(categories)..where((c) => c.id.equals(id))).go();

  /// How many transactions/budgets/recurring rules currently reference
  /// [categoryId] - what the delete-confirmation copy in Settings >
  /// Categories needs so it can tell the user what's about to move to
  /// "Other" instead of just claiming a bare "delete."
  Future<CategoryUsage> usageOf(int categoryId) async {
    final txCount = (await (select(
      transactions,
    )..where((t) => t.categoryId.equals(categoryId))).get()).length;
    final budgetCount =
        (await (select(budgets)..where(
                  (b) =>
                      b.categoryId.equals(categoryId) &
                      b.amountPaise.isBiggerThanValue(0),
                ))
                .get())
            .length;
    final ruleCount = (await (select(
      recurringRules,
    )..where((r) => r.categoryId.equals(categoryId))).get()).length;
    return CategoryUsage(
      transactionCount: txCount,
      budgetCount: budgetCount,
      recurringRuleCount: ruleCount,
    );
  }

  /// Deletes category [id], first moving every transaction/recurring rule
  /// pointing at it over to [fallbackId] - both hold a restrict-on-delete FK
  /// to categories (tables.dart), so deleting [id] first would just throw.
  ///
  /// Budgets are moved the same way *unless* [fallbackId] already has one for
  /// the same `periodStart`: the `(categoryId, periodStart)` unique key
  /// (tables.dart) forbids two budgets for the same category+month, so that
  /// one is left alone and cascade-deletes with [id] instead (budgets hold
  /// `onDelete: cascade`, not `restrict`) - the alternative would be
  /// silently overwriting whichever budget "wins," which is worse than just
  /// letting the now-redundant one go.
  ///
  /// Runs in one drift transaction so a failure partway through can't leave
  /// some rows reassigned and others not. Returns the [CategoryUsage] that
  /// was reassigned. Callers are responsible for [fallbackId] being a real,
  /// different category - the UI guarantees this by protecting "Other" from
  /// deletion in the first place (see CategoriesScreen).
  Future<CategoryUsage> deleteCategoryReassigningTo(
    int id,
    int fallbackId,
  ) async {
    if (id == fallbackId) {
      throw ArgumentError.value(
        fallbackId,
        'fallbackId',
        'Cannot reassign a category to itself',
      );
    }

    return transaction(() async {
      final usage = await usageOf(id);

      if (usage.transactionCount > 0) {
        await (update(transactions)..where((t) => t.categoryId.equals(id)))
            .write(TransactionsCompanion(categoryId: Value(fallbackId)));
      }
      if (usage.recurringRuleCount > 0) {
        await (update(recurringRules)..where((r) => r.categoryId.equals(id)))
            .write(RecurringRulesCompanion(categoryId: Value(fallbackId)));
      }
      if (usage.budgetCount > 0) {
        // A zero-amount row only means "this budget ended here" (see
        // BudgetRepository.removeForMonth). Moved onto [fallbackId] it would
        // end that category's own budget instead, so it goes with [id].
        await (delete(budgets)
              ..where((b) => b.categoryId.equals(id) & b.amountPaise.equals(0)))
            .go();
        final staleBudgets = await (select(
          budgets,
        )..where((b) => b.categoryId.equals(id))).get();
        for (final budget in staleBudgets) {
          final conflict =
              await (select(budgets)..where(
                    (b) =>
                        b.categoryId.equals(fallbackId) &
                        b.periodStart.equals(budget.periodStart),
                  ))
                  .getSingleOrNull();
          // Other already has a budget for this period - leave this one
          // alone, it cascade-deletes with the category just below.
          if (conflict != null) continue;
          await (update(budgets)..where((b) => b.id.equals(budget.id))).write(
            BudgetsCompanion(categoryId: Value(fallbackId)),
          );
        }
      }

      await (delete(categories)..where((c) => c.id.equals(id))).go();
      return usage;
    });
  }
}
