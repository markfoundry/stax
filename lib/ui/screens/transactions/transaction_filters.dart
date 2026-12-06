import 'package:flutter/material.dart' show DateTimeRange, immutable;
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/utils/clock.dart';

import '../../utils/formatters.dart';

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

  /// [dateRange] as the instants it covers: the start of its first day up to
  /// (not including) the start of the day after its last. Null with no date
  /// range. The Activity list reads exactly this window from the database.
  ({DateTime from, DateTime toExclusive})? get dateWindow {
    final range = dateRange;
    if (range == null) return null;
    return (
      from: DateTime(range.start.year, range.start.month, range.start.day),
      toExclusive: DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
      ).add(const Duration(days: 1)),
    );
  }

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

    final window = dateWindow;
    if (window != null &&
        (t.occurredAt.isBefore(window.from) ||
            !t.occurredAt.isBefore(window.toExclusive))) {
      return false;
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

/// What the Activity summary card says its totals cover: "All time" when
/// nothing narrows the list, else the month being shown ("November"), the date
/// range ("Nov 1 - 28"), the number of other things narrowing it ("3
/// filters"), or the first of those and the last ("Nov 1 - 28 · 2 filters").
/// A date range replaces [monthLabel]: the screen never applies both.
///
/// [typeChip] is the All/Expense/Income chip under the search box and
/// [searching] a non-empty search; each counts as one filter unless the filter
/// sheet already constrains the same thing (the sheet's own type filter).
String summaryScopeLabel(
  TransactionFilters filters, {
  bool typeChip = false,
  bool searching = false,
  String? monthLabel,
  DateTime? now,
}) {
  final range = filters.dateRange;
  var others = filters.activeGroupCount - (range != null ? 1 : 0);
  if (typeChip && filters.type == null) others++;
  if (searching) others++;

  final parts = [
    if (range != null) _dateRangeLabel(range, now ?? appNow()) else ?monthLabel,
    if (others > 0) '$others ${others == 1 ? 'filter' : 'filters'}',
  ];
  return parts.isEmpty ? 'All time' : parts.join(' · ');
}

/// "Nov 28", "Nov 1 - 28", "Oct 28 - Nov 3"; the year is added when the range
/// is not wholly in [now]'s year ("Nov 1 - 28, 2025", "Dec 28, 2025 - Jan 3,
/// 2026").
String _dateRangeLabel(DateTimeRange range, DateTime now) {
  final start = range.start;
  final end = range.end;
  String md(DateTime d) => '${monthShortName(d.month)} ${d.day}';

  if (start.year != end.year) {
    return '${md(start)}, ${start.year} - ${md(end)}, ${end.year}';
  }
  final year = end.year == now.year ? '' : ', ${end.year}';
  if (start.month == end.month) {
    final days = start.day == end.day ? '' : ' - ${end.day}';
    return '${md(start)}$days$year';
  }
  return '${md(start)} - ${md(end)}$year';
}
