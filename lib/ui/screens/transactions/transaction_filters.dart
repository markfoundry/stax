import 'package:flutter/material.dart' show DateTimeRange, immutable;
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

/// One screen's worth of Transactions-list filter state: every field here is
/// ANDed together, and empty/null means "no constraint" on that field.
/// Session-only by design (see transactions_screen.dart's header comment) -
/// never persisted, so there's no `copyWith(null-means-clear)` ambiguity to
/// solve; callers that want to change one field build a fresh instance via
/// [withType] or one of the `withoutX` helpers below instead.
@immutable
class TransactionFilters {
  final Set<int> categoryIds;
  final Set<int> accountIds;
  final Set<int> tagIds;
  final TransactionType? type;
  final DateTimeRange? dateRange;
  final int? minAmountPaise;
  final int? maxAmountPaise;

  const TransactionFilters({
    this.categoryIds = const {},
    this.accountIds = const {},
    this.tagIds = const {},
    this.type,
    this.dateRange,
    this.minAmountPaise,
    this.maxAmountPaise,
  });

  static const empty = TransactionFilters();

  bool get isActive =>
      categoryIds.isNotEmpty ||
      accountIds.isNotEmpty ||
      tagIds.isNotEmpty ||
      type != null ||
      dateRange != null ||
      minAmountPaise != null ||
      maxAmountPaise != null;

  /// Number of distinct filter groups in use - what the filter button's
  /// badge counts, not a sum of individual values (5 categories picked is
  /// still 1 active group).
  int get activeGroupCount => [
    categoryIds.isNotEmpty,
    accountIds.isNotEmpty,
    tagIds.isNotEmpty,
    type != null,
    dateRange != null,
    minAmountPaise != null || maxAmountPaise != null,
  ].where((active) => active).length;

  /// Whether [t] satisfies every active constraint. [tagsByTransaction]
  /// mirrors tagsByTransactionProvider's shape - a transaction with no entry
  /// in it is treated as having no tags.
  bool matches(Transaction t, Map<int, List<Tag>> tagsByTransaction) {
    if (type != null && t.type != type) return false;
    if (categoryIds.isNotEmpty && !categoryIds.contains(t.categoryId)) {
      return false;
    }
    if (accountIds.isNotEmpty && !accountIds.contains(t.accountId)) {
      return false;
    }
    if (minAmountPaise != null && t.amountPaise < minAmountPaise!) {
      return false;
    }
    if (maxAmountPaise != null && t.amountPaise > maxAmountPaise!) {
      return false;
    }

    final range = dateRange;
    if (range != null) {
      final startOfDay = DateTime(
        range.start.year,
        range.start.month,
        range.start.day,
      );
      final endExclusive = DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
      ).add(const Duration(days: 1));
      if (t.occurredAt.isBefore(startOfDay) ||
          !t.occurredAt.isBefore(endExclusive)) {
        return false;
      }
    }

    if (tagIds.isNotEmpty) {
      final txTagIds = {
        for (final tag in tagsByTransaction[t.id] ?? const <Tag>[]) tag.id,
      };
      if (txTagIds.intersection(tagIds).isEmpty) return false;
    }

    return true;
  }

  TransactionFilters withType(TransactionType? type) => TransactionFilters(
    categoryIds: categoryIds,
    accountIds: accountIds,
    tagIds: tagIds,
    type: type,
    dateRange: dateRange,
    minAmountPaise: minAmountPaise,
    maxAmountPaise: maxAmountPaise,
  );

  TransactionFilters withoutCategories() => TransactionFilters(
    accountIds: accountIds,
    tagIds: tagIds,
    type: type,
    dateRange: dateRange,
    minAmountPaise: minAmountPaise,
    maxAmountPaise: maxAmountPaise,
  );

  TransactionFilters withoutAccounts() => TransactionFilters(
    categoryIds: categoryIds,
    tagIds: tagIds,
    type: type,
    dateRange: dateRange,
    minAmountPaise: minAmountPaise,
    maxAmountPaise: maxAmountPaise,
  );

  TransactionFilters withoutTags() => TransactionFilters(
    categoryIds: categoryIds,
    accountIds: accountIds,
    type: type,
    dateRange: dateRange,
    minAmountPaise: minAmountPaise,
    maxAmountPaise: maxAmountPaise,
  );

  TransactionFilters withoutDateRange() => TransactionFilters(
    categoryIds: categoryIds,
    accountIds: accountIds,
    tagIds: tagIds,
    type: type,
    minAmountPaise: minAmountPaise,
    maxAmountPaise: maxAmountPaise,
  );

  TransactionFilters withoutAmountRange() => TransactionFilters(
    categoryIds: categoryIds,
    accountIds: accountIds,
    tagIds: tagIds,
    type: type,
    dateRange: dateRange,
  );
}
