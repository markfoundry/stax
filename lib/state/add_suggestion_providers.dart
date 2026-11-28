import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/daos/transaction_suggestions.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import 'database_providers.dart';

/// The category the newest entry of each type used, for the Add screen's
/// default pick. A type with no usable history has no entry. Read once when
/// Add opens, so the default does not shift under the user mid-entry.
final lastUsedCategoryIdsProvider =
    FutureProvider.autoDispose<Map<TransactionType, int>>((ref) async {
      final repo = ref.watch(transactionRepositoryProvider);
      final result = <TransactionType, int>{};
      for (final type in TransactionType.values) {
        final id = await repo.lastUsedCategoryId(type);
        if (id != null) result[type] = id;
      }
      return result;
    });

/// Every distinct payee of one [TransactionType], newest first, read once
/// when Add opens. Narrow it with [suggestPayees] as the user types.
final payeeHistoryProvider = FutureProvider.autoDispose
    .family<List<PayeeUse>, TransactionType>(
      (ref, type) =>
          ref.watch(transactionRepositoryProvider).payeeHistory(type),
    );

/// Up to [limit] payees from [history] (newest first) for what is typed.
///
/// With nothing typed it mixes the most recent payees with the most used
/// ones, one then the other. With text, only payees containing it
/// (ignoring case) are offered, those starting with it first. Each payee
/// appears once.
List<PayeeUse> suggestPayees(
  List<PayeeUse> history,
  String typed, {
  int limit = 6,
}) {
  final query = typed.trim().toLowerCase();
  if (query.isEmpty) return _recentAndFrequent(history).take(limit).toList();

  final starting = <PayeeUse>[];
  final containing = <PayeeUse>[];
  for (final use in history) {
    final name = use.payee.toLowerCase();
    if (name.startsWith(query)) {
      starting.add(use);
    } else if (name.contains(query)) {
      containing.add(use);
    }
  }
  return [
    ..._recentAndFrequent(starting),
    ..._recentAndFrequent(containing),
  ].take(limit).toList();
}

/// Alternates the newest entry with the most used one, skipping repeats.
/// Ties in use count keep the newer payee first.
List<PayeeUse> _recentAndFrequent(List<PayeeUse> newestFirst) {
  final byUse = List<int>.generate(newestFirst.length, (i) => i)
    ..sort((a, b) {
      final byCount = newestFirst[b].uses.compareTo(newestFirst[a].uses);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  final seen = <int>{};
  final result = <PayeeUse>[];
  for (var i = 0; i < newestFirst.length; i++) {
    for (final index in [i, byUse[i]]) {
      if (seen.add(index)) result.add(newestFirst[index]);
    }
  }
  return result;
}
