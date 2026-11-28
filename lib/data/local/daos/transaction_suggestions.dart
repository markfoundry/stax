import 'package:drift/drift.dart';

import '../enums.dart';
import '../models/query_results.dart';
import 'transaction_repository.dart';

/// Read-only lookups the Add screen uses to pre-fill an entry. They live in
/// an extension so the repository's generated part file is untouched.
extension TransactionSuggestions on TransactionRepository {
  /// The category of the newest [type] transaction (by when it happened, the
  /// later row winning a tie), or null with no usable history.
  ///
  /// A transaction posted by a recurring rule is skipped, so rent landing on
  /// the 1st does not become the default for the next coffee. So is one whose
  /// category is archived or no longer fits [type].
  Future<int?> lastUsedCategoryId(TransactionType type) async {
    final kind = type == TransactionType.expense
        ? CategoryKind.expense
        : CategoryKind.income;
    final query =
        select(transactions).join([
            innerJoin(
              categories,
              categories.id.equalsExp(transactions.categoryId),
            ),
          ])
          ..where(
            transactions.type.equalsValue(type) &
                transactions.recurringRuleId.isNull() &
                categories.archived.equals(false) &
                categories.kind.isInValues([kind, CategoryKind.both]),
          )
          ..orderBy([
            OrderingTerm.desc(transactions.occurredAt),
            OrderingTerm.desc(transactions.id),
          ])
          ..limit(1);
    final row = await query.getSingleOrNull();
    return row?.readTable(transactions).categoryId;
  }

  /// Distinct payees of [type] transactions, newest first. Payees match
  /// ignoring case and surrounding spaces; blank ones are skipped. Each
  /// carries the use count and the category and account of its newest
  /// transaction.
  ///
  /// Reads at most the [scanLimit] newest rows, which bounds the work on a
  /// large history while still covering years of typical use.
  Future<List<PayeeUse>> payeeHistory(
    TransactionType type, {
    int scanLimit = 2000,
  }) async {
    final rows =
        await (select(transactions)
              ..where((t) => t.type.equalsValue(type) & t.payee.isNotNull())
              ..orderBy([
                (t) => OrderingTerm.desc(t.occurredAt),
                (t) => OrderingTerm.desc(t.id),
              ])
              ..limit(scanLimit))
            .get();

    // Insertion order is first sight, which is newest first.
    final newest = <String, PayeeUse>{};
    for (final row in rows) {
      final payee = row.payee!.trim();
      if (payee.isEmpty) continue;
      final key = payee.toLowerCase();
      final seen = newest[key];
      newest[key] = seen == null
          ? PayeeUse(
              payee: payee,
              uses: 1,
              lastUsedAt: row.occurredAt,
              categoryId: row.categoryId,
              accountId: row.accountId,
            )
          : PayeeUse(
              payee: seen.payee,
              uses: seen.uses + 1,
              lastUsedAt: seen.lastUsedAt,
              categoryId: seen.categoryId,
              accountId: seen.accountId,
            );
    }
    return newest.values.toList();
  }
}
