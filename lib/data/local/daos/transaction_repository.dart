import 'package:drift/drift.dart';

import '../app_database.dart';
import '../enums.dart';
import '../models/query_results.dart';
import '../tables.dart';
import '../utils/month_range.dart';

part 'transaction_repository.g.dart';

/// A transaction removed by [TransactionRepository.deleteForUndo], plus every
/// row that pointed at it, so [TransactionRepository.restoreDeleted] can put
/// it back exactly as it was.
class DeletedTransaction {
  /// The row as it was, id and timestamps included.
  final Transaction transaction;

  /// Tags that were attached (the tag-link rows go with the transaction).
  final List<int> tagIds;

  /// Pending captures whose `transactionId` pointed here (set to null by the
  /// delete).
  final List<int> linkedCaptureIds;

  /// Pending captures that flagged this row as their possible duplicate (set
  /// to null by the delete).
  final List<int> duplicateCaptureIds;

  const DeletedTransaction({
    required this.transaction,
    this.tagIds = const [],
    this.linkedCaptureIds = const [],
    this.duplicateCaptureIds = const [],
  });
}

@DriftAccessor(tables: [Transactions, Categories])
class TransactionRepository extends DatabaseAccessor<AppDatabase>
    with _$TransactionRepositoryMixin {
  TransactionRepository(super.db);

  Future<int> create(TransactionsCompanion entry) =>
      into(transactions).insert(entry);

  Future<Transaction?> getById(int id) =>
      (select(transactions)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<Transaction>> getAll() => (select(
    transactions,
  )..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])).get();

  Stream<List<Transaction>> watchAll() => (select(
    transactions,
  )..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])).watch();

  /// Bumps [Transactions.updatedAt] to now regardless of what [entry]
  /// contains, so callers never have to remember to do it themselves.
  Future<int> updateTransaction(int id, TransactionsCompanion entry) {
    final withTimestamp = entry.copyWith(updatedAt: Value(DateTime.now()));
    return (update(
      transactions,
    )..where((t) => t.id.equals(id))).write(withTimestamp);
  }

  Future<int> deleteTransaction(int id) =>
      (delete(transactions)..where((t) => t.id.equals(id))).go();

  /// [deleteTransaction] that first records what [restoreDeleted] needs: the
  /// whole row, its tag ids, and the pending captures that point at it (their
  /// links are cleared by the delete). One drift transaction, so a failed
  /// delete leaves nothing half done. Null when [id] does not exist.
  Future<DeletedTransaction?> deleteForUndo(int id) => transaction(() async {
    final row = await getById(id);
    if (row == null) return null;

    final db = attachedDatabase;
    final tagIds = await (select(
      db.transactionTags,
    )..where((l) => l.transactionId.equals(id))).map((l) => l.tagId).get();
    final linked = await (select(
      db.pendingCaptures,
    )..where((c) => c.transactionId.equals(id))).map((c) => c.id).get();
    final duplicates = await (select(
      db.pendingCaptures,
    )..where((c) => c.possibleDuplicateOf.equals(id))).map((c) => c.id).get();

    await deleteTransaction(id);
    return DeletedTransaction(
      transaction: row,
      tagIds: tagIds,
      linkedCaptureIds: linked,
      duplicateCaptureIds: duplicates,
    );
  });

  /// Puts [deleted] back with its original id, fields, source, receipt path,
  /// created/updated stamps, tags and capture links, in one drift transaction.
  /// Ids are AUTOINCREMENT, so a new row can never have taken the old one.
  ///
  /// Returns false, changing nothing, when the id is already in use again
  /// (a backup restore swapped the data) or the category is gone. An account
  /// or recurring rule that was deleted since is dropped from the row (what
  /// the foreign key would have done), tags that were deleted are skipped, and
  /// a capture is only re-pointed if it has not been linked elsewhere since.
  Future<bool> restoreDeleted(
    DeletedTransaction deleted,
  ) => transaction(() async {
    final row = deleted.transaction;
    final db = attachedDatabase;

    if (await getById(row.id) != null) return false;
    final category = await (select(
      db.categories,
    )..where((c) => c.id.equals(row.categoryId))).getSingleOrNull();
    if (category == null) return false;

    final accountId = row.accountId;
    final accountKept =
        accountId != null &&
        await (select(
              db.accounts,
            )..where((a) => a.id.equals(accountId))).getSingleOrNull() !=
            null;
    final ruleId = row.recurringRuleId;
    final ruleKept =
        ruleId != null &&
        await (select(
              db.recurringRules,
            )..where((r) => r.id.equals(ruleId))).getSingleOrNull() !=
            null;

    await into(transactions).insert(
      row
          .toCompanion(false)
          .copyWith(
            accountId: Value(accountKept ? accountId : null),
            recurringRuleId: Value(ruleKept ? ruleId : null),
          ),
    );

    if (deleted.tagIds.isNotEmpty) {
      final liveTagIds = await (select(
        db.tags,
      )..where((t) => t.id.isIn(deleted.tagIds))).map((t) => t.id).get();
      await db.tagRepository.setTagsForTransaction(row.id, liveTagIds);
    }

    if (deleted.linkedCaptureIds.isNotEmpty) {
      await (update(db.pendingCaptures)..where(
            (c) =>
                c.id.isIn(deleted.linkedCaptureIds) & c.transactionId.isNull(),
          ))
          .write(PendingCapturesCompanion(transactionId: Value(row.id)));
    }
    if (deleted.duplicateCaptureIds.isNotEmpty) {
      await (update(db.pendingCaptures)..where(
            (c) =>
                c.id.isIn(deleted.duplicateCaptureIds) &
                c.possibleDuplicateOf.isNull(),
          ))
          .write(PendingCapturesCompanion(possibleDuplicateOf: Value(row.id)));
    }
    return true;
  });

  /// [create] plus setting [tagIds] on the new row, in one drift transaction
  /// (via [attachedDatabase.tagRepository] - drift routes DAO calls made
  /// inside a transaction() callback through the same connection, so this
  /// stays atomic without duplicating TagRepository.setTagsForTransaction's
  /// logic here). Backs AddScreen's save, the only place a transaction is
  /// created with user-picked tags.
  Future<int> createWithTags(TransactionsCompanion entry, List<int> tagIds) {
    return transaction(() async {
      final id = await create(entry);
      await attachedDatabase.tagRepository.setTagsForTransaction(id, tagIds);
      return id;
    });
  }

  /// [updateTransaction] plus replacing [id]'s tags with [tagIds] - the
  /// edit-mode counterpart to [createWithTags].
  Future<void> updateTransactionWithTags(
    int id,
    TransactionsCompanion entry,
    List<int> tagIds,
  ) {
    return transaction(() async {
      await updateTransaction(id, entry);
      await attachedDatabase.tagRepository.setTagsForTransaction(id, tagIds);
    });
  }

  /// All transactions that occurred in [year]-[month], newest first.
  /// Backs the Transactions list screen.
  Stream<List<Transaction>> transactionsForMonth(int year, int month) {
    final range = monthRange(year, month);
    return (select(transactions)
          ..where(
            (t) =>
                t.occurredAt.isBiggerOrEqualValue(range.start) &
                t.occurredAt.isSmallerThanValue(range.endExclusive),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
        .watch();
  }

  /// Transactions that occurred in `[from, toExclusive)`, newest first; a
  /// null bound is open, so both null is the whole table. Backs the Activity
  /// list, which reads only the window it shows (a month, a date-range
  /// filter) instead of every row. The `occurred_at` index serves both the
  /// window and the ordering.
  Stream<List<Transaction>> watchInRange({
    DateTime? from,
    DateTime? toExclusive,
  }) {
    final query = select(transactions)
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]);
    if (from != null) {
      query.where((t) => t.occurredAt.isBiggerOrEqualValue(from));
    }
    if (toExclusive != null) {
      query.where((t) => t.occurredAt.isSmallerThanValue(toExclusive));
    }
    return query.watch();
  }

  /// Expense rows that occurred on or after [since], oldest first. Read-only
  /// input for subscription detection; every row here is already confirmed
  /// (pending SMS captures live in their own table).
  Stream<List<Transaction>> watchExpensesSince(DateTime since) {
    return (select(transactions)
          ..where(
            (t) =>
                t.type.equalsValue(TransactionType.expense) &
                t.occurredAt.isBiggerOrEqualValue(since),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
        .watch();
  }

  /// Most recent transactions across all months, for a "recent activity"
  /// list on Home.
  Stream<List<Transaction>> recentTransactions(int limit) {
    return (select(transactions)
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])
          ..limit(limit))
        .watch();
  }

  /// Total expense per category for [year]-[month], largest first. Backs
  /// the Home donut and the Analytics breakdown.
  Future<List<CategorySpend>> spendByCategoryForMonth(
    int year,
    int month,
  ) async {
    final range = monthRange(year, month);
    final totalPaise = transactions.amountPaise.sum();

    final query =
        selectOnly(transactions).join([
            innerJoin(
              categories,
              categories.id.equalsExp(transactions.categoryId),
            ),
          ])
          ..addColumns([
            totalPaise,
            categories.id,
            categories.name,
            categories.color,
          ])
          ..where(
            transactions.type.equalsValue(TransactionType.expense) &
                transactions.occurredAt.isBiggerOrEqualValue(range.start) &
                transactions.occurredAt.isSmallerThanValue(range.endExclusive),
          )
          ..groupBy([categories.id])
          ..orderBy([OrderingTerm.desc(totalPaise)]);

    final rows = await query.get();
    return rows
        .map(
          (row) => CategorySpend(
            categoryId: row.read(categories.id)!,
            categoryName: row.read(categories.name)!,
            categoryColor: row.read(categories.color)!,
            totalPaise: row.read(totalPaise) ?? 0,
          ),
        )
        .toList();
  }

  /// The [limit] expense categories used most often since [since],
  /// most-used first (a tie goes to the one used most recently). Ranked by
  /// how many times a category was logged, not by amount, and archived
  /// categories are left out. Backs the Quick add widget's category chips.
  Future<List<CategoryUse>> mostUsedExpenseCategories({
    required DateTime since,
    int limit = 3,
  }) async {
    final uses = transactions.id.count();
    final lastUsed = transactions.occurredAt.max();

    final query =
        selectOnly(transactions).join([
            innerJoin(
              categories,
              categories.id.equalsExp(transactions.categoryId),
            ),
          ])
          ..addColumns([
            uses,
            lastUsed,
            categories.id,
            categories.name,
            categories.color,
          ])
          ..where(
            transactions.type.equalsValue(TransactionType.expense) &
                transactions.occurredAt.isBiggerOrEqualValue(since) &
                categories.archived.equals(false),
          )
          ..groupBy([categories.id])
          ..orderBy([OrderingTerm.desc(uses), OrderingTerm.desc(lastUsed)])
          ..limit(limit);

    final rows = await query.get();
    return rows
        .map(
          (row) => CategoryUse(
            categoryId: row.read(categories.id)!,
            categoryName: row.read(categories.name)!,
            categoryColor: row.read(categories.color)!,
            uses: row.read(uses) ?? 0,
          ),
        )
        .toList();
  }

  /// Sum of all expense transactions in [year]-[month].
  Future<int> totalSpentForMonth(int year, int month) =>
      _totalForMonth(year, month, TransactionType.expense);

  /// Sum of all income transactions in [year]-[month].
  Future<int> totalIncomeForMonth(int year, int month) =>
      _totalForMonth(year, month, TransactionType.income);

  Future<int> _totalForMonth(int year, int month, TransactionType type) async {
    final range = monthRange(year, month);
    final totalPaise = transactions.amountPaise.sum();

    final query = selectOnly(transactions)
      ..addColumns([totalPaise])
      ..where(
        transactions.type.equalsValue(type) &
            transactions.occurredAt.isBiggerOrEqualValue(range.start) &
            transactions.occurredAt.isSmallerThanValue(range.endExclusive),
      );

    final row = await query.getSingle();
    return row.read(totalPaise) ?? 0;
  }

  /// Total expense for every calendar day of [year]-[month], oldest first -
  /// index 0 is the 1st, with 0 for any day nothing was spent. Length always
  /// equals that month's day count regardless of what "today" is; callers
  /// that only want the days elapsed so far (e.g. the home-screen "Spend
  /// trend" widget's sparkline, via HomeWidgetService) slice it themselves.
  ///
  /// Fetches the month's expense rows once and buckets them in Dart rather
  /// than a GROUP BY on a per-day SQL expression - unlike [monthlyTotals]
  /// (N single-row SUMs, one per month) this pulls every row for the month,
  /// a heavier query than that precedent. Kept this way because drift
  /// stores [Transaction.occurredAt] as unix seconds: a SQL-side day bucket
  /// needs an explicit local-time modifier or it buckets by UTC day,
  /// silently misfiling anything near midnight versus this method's use of
  /// the already-local-time `DateTime.day`. Worth revisiting with a proper
  /// local-time-aware query if a month's transaction count ever gets large
  /// enough for this to matter.
  Future<List<int>> dailySpendForMonth(int year, int month) async {
    final range = monthRange(year, month);

    final rows =
        await (select(transactions)..where(
              (t) =>
                  t.type.equalsValue(TransactionType.expense) &
                  t.occurredAt.isBiggerOrEqualValue(range.start) &
                  t.occurredAt.isSmallerThanValue(range.endExclusive),
            ))
            .get();

    final totals = List<int>.filled(daysInMonth(year, month), 0);
    for (final row in rows) {
      totals[row.occurredAt.day - 1] += row.amountPaise;
    }
    return totals;
  }

  /// Total amount of [type] for each of the trailing [months] calendar
  /// months ending at [endYear]-[endMonth] inclusive, oldest first. Backs
  /// the Analytics trend chart (both the Spending and Income toggle states
  /// call this with a different [type]).
  ///
  /// Implemented as [months] calls to [_totalForMonth] rather than a single
  /// GROUP BY query - a handful of lookups against a local SQLite table is
  /// cheap, and avoids hand-rolling month-bucketing SQL on top of drift's
  /// unix-seconds `DateTime` storage.
  Future<List<MonthSpend>> monthlyTotals(
    int endYear,
    int endMonth,
    TransactionType type, {
    int months = 6,
  }) async {
    final results = <MonthSpend>[];
    for (var i = months - 1; i >= 0; i--) {
      // DateTime normalizes an out-of-range month (e.g. month 0 -> December
      // of the prior year), so this walks backwards across year boundaries
      // the same way monthRange() walks forward across them.
      final target = DateTime(endYear, endMonth - i);
      final total = await _totalForMonth(target.year, target.month, type);
      results.add(
        MonthSpend(year: target.year, month: target.month, totalPaise: total),
      );
    }
    return results;
  }
}
