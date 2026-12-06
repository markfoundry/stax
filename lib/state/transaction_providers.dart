import 'dart:async';

import 'package:drift/drift.dart' show BaseAggregate, TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/utils/clock.dart';

import 'database_providers.dart';
import 'month_math.dart';

export 'month_math.dart';

MonthKey currentMonthKey() {
  final now = appNow();
  return (year: now.year, month: now.month);
}

/// The real wall-clock month, as a provider rather than a bare
/// `DateTime.now()` read.
///
/// `build()` only runs once, so this would freeze at whatever month the
/// process started in - [syncToNow] is what re-reads the clock, and
/// `StaxApp` calls it on every resume and on a timer that fires at each
/// midnight. Anything keyed to "the current month" (the home-widget sync,
/// budget alerts, the default view) must go through this rather than
/// calling [currentMonthKey] inline, or it will silently keep serving last
/// month once the process outlives a rollover.
class CurrentMonth extends Notifier<MonthKey> {
  @override
  MonthKey build() => currentMonthKey();

  /// Re-reads the clock. No-ops when the month hasn't actually changed, so
  /// the every-resume call doesn't churn dependents.
  void syncToNow() {
    final now = currentMonthKey();
    if (now != state) state = now;
  }
}

final currentMonthProvider = NotifierProvider<CurrentMonth, MonthKey>(
  CurrentMonth.new,
);

/// Today's date at midnight, as a provider so "days left this month" moves
/// at midnight instead of at the next unrelated rebuild. Like
/// [CurrentMonth], [syncToNow] is what re-reads the clock.
class Today extends Notifier<DateTime> {
  @override
  DateTime build() => _dateOnly(appNow());

  void syncToNow() {
    final today = _dateOnly(appNow());
    if (today != state) state = today;
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

final todayProvider = NotifierProvider<Today, DateTime>(Today.new);

/// The month of the oldest transaction, or null with none. One aggregate
/// query (no rows loaded) that follows every write to the table.
final earliestMonthProvider = StreamProvider<MonthKey?>((ref) {
  final db = ref.watch(databaseProvider);
  final first = db.transactions.occurredAt.min();
  final query = db.selectOnly(db.transactions)..addColumns([first]);
  return query.watchSingle().map((row) {
    final at = row.read(first);
    return at == null ? null : (year: at.year, month: at.month);
  });
});

/// The months the user may browse: earliest transaction month to the current
/// month. Until the first read lands (or with no transactions) that is just
/// the current month.
final monthBoundsProvider = Provider<MonthBounds>(
  (ref) => monthBounds(
    earliest: ref.watch(earliestMonthProvider).value,
    current: ref.watch(currentMonthProvider),
  ),
);

/// The month Home/Analytics/Budgets are currently looking at.
///
/// Watches [currentMonthProvider], so a rollover rebuilds this back onto
/// the new month instead of stranding every screen on the old one - a
/// rollover deliberately resets the user's choice, since the alternative is
/// silently leaving them parked on a month that is no longer current.
/// [CurrentMonth.syncToNow] only writes when the month really changed, so
/// the every-resume call leaves a browsed month alone.
///
/// Browsing is for reading only: budget alerts and the home-screen widgets
/// key off [currentMonthProvider], never this.
class SelectedMonth extends Notifier<MonthKey> {
  @override
  MonthKey build() => ref.watch(currentMonthProvider);

  /// Jumps to [month], held inside [monthBoundsProvider].
  void select(MonthKey month) =>
      state = clampToBounds(month, ref.read(monthBoundsProvider));

  /// Pages by [delta] months (negative = earlier), stopping at the bounds.
  void shift(int delta) => select(shiftMonth(state, delta));

  /// Back to the real current month.
  void jumpToCurrent() => state = ref.read(currentMonthProvider);
}

final selectedMonthProvider = NotifierProvider<SelectedMonth, MonthKey>(
  SelectedMonth.new,
);

/// True while the user is looking at a finished month. Home and Budgets
/// swap the "left to spend" / pace wording for a closed-month summary.
final selectedMonthIsPastProvider = Provider<bool>(
  (ref) => isPastMonth(
    ref.watch(selectedMonthProvider),
    ref.watch(currentMonthProvider),
  ),
);

final categoriesProvider = StreamProvider<List<Category>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchAll(),
);

final accountsProvider = StreamProvider<List<Account>>(
  (ref) => ref.watch(accountRepositoryProvider).watchAll(),
);

final budgetsProvider = StreamProvider<List<Budget>>(
  (ref) => ref.watch(budgetRepositoryProvider).watchAll(),
);

/// All recurring rules. Backs Settings' "Recurring entries" row (active
/// count) and its list screen.
final recurringRulesProvider = StreamProvider<List<RecurringRule>>(
  (ref) => ref.watch(recurringRuleRepositoryProvider).watchAll(),
);

/// All savings goals. Backs the (future) Savings Goals screen.
final savingsGoalsProvider = StreamProvider<List<SavingsGoal>>(
  (ref) => ref.watch(savingsGoalRepositoryProvider).watchAll(),
);

/// All tags. Backs Settings' Tags screen and the tag picker in AddScreen.
final tagsProvider = StreamProvider<List<Tag>>(
  (ref) => ref.watch(tagRepositoryProvider).watchAll(),
);

/// Every transaction-tag link, across every transaction.
final transactionTagLinksProvider = StreamProvider<List<TransactionTag>>(
  (ref) => ref.watch(tagRepositoryProvider).watchAllLinks(),
);

/// transactionId -> its tags (name-ordered), derived from [tagsProvider] +
/// [transactionTagLinksProvider] - the tag equivalent of the
/// categoriesById/accountsById maps the Transactions screen already builds
/// locally for itself, just shared here since Transactions and Home's
/// recent row both want it. A transaction with no tags simply has no entry.
final tagsByTransactionProvider = Provider<Map<int, List<Tag>>>((ref) {
  final allTags = ref.watch(tagsProvider).value ?? const <Tag>[];
  final links = ref.watch(transactionTagLinksProvider).value ?? const [];
  final tagsById = {for (final tag in allTags) tag.id: tag};

  final result = <int, List<Tag>>{};
  for (final link in links) {
    final tag = tagsById[link.tagId];
    if (tag == null) continue;
    result.putIfAbsent(link.transactionId, () => []).add(tag);
  }
  return result;
});

/// Tag ids attached to one transaction, as an async value so AddScreen can
/// tell "not loaded yet" (null) apart from "genuinely no tags" (an empty
/// list) when seeding its local tag selection for an existing transaction.
///
/// Derived from the reactive [transactionTagLinksProvider] stream and
/// autoDispose, both deliberately. It used to be a plain (non-autoDispose)
/// `FutureProvider.family` that read the repository once, and since nothing
/// in the app ever called `ref.invalidate`, the result was cached for the
/// life of the process: removing a tag, saving, then reopening the same
/// transaction re-seeded the selection from the stale list and silently
/// re-attached the tag the user had just removed. Deriving from the stream
/// means it can't go stale, and autoDispose stops one entry accumulating
/// per transaction ever edited.
final transactionTagIdsProvider = FutureProvider.autoDispose
    .family<List<int>, int>((ref, transactionId) async {
      final links = await ref.watch(transactionTagLinksProvider.future);
      return [
        for (final link in links)
          if (link.transactionId == transactionId) link.tagId,
      ];
    });

/// The date window the Activity list reads: `[from, toExclusive)`, a null
/// bound being open (both null is All time).
typedef TransactionWindow = ({DateTime? from, DateTime? toExclusive});

/// The transactions inside one [TransactionWindow], newest first. The
/// Activity screen watches only the window it shows, so a month view reads
/// that month's rows from SQL rather than the whole table. autoDispose, so
/// paging through months does not keep a stream open per month visited.
final transactionsInWindowProvider = StreamProvider.autoDispose
    .family<List<Transaction>, TransactionWindow>(
      (ref, window) => ref
          .watch(transactionRepositoryProvider)
          .watchInRange(from: window.from, toExclusive: window.toExclusive),
    );

/// A counter that moves on every write to the transactions table and holds
/// no rows. Providers that only need to know "something changed" (the
/// multi-month trend) watch this; they used to watch a stream of every
/// transaction, which re-read the whole table on each write.
final transactionsRevisionProvider = StreamProvider<int>((ref) {
  final db = ref.watch(databaseProvider);
  final controller = StreamController<int>();
  var revision = 0;
  controller.add(revision);
  final updates = db
      .tableUpdates(TableUpdateQuery.onTable(db.transactions))
      .listen((_) => controller.add(++revision));
  ref.onDispose(() {
    updates.cancel();
    controller.close();
  });
  return controller.stream;
});

/// Most recent transactions across all time, for Home's activity row.
final recentTransactionsProvider =
    StreamProvider.family<List<Transaction>, int>(
      (ref, limit) =>
          ref.watch(transactionRepositoryProvider).recentTransactions(limit),
    );

final transactionsForMonthProvider =
    StreamProvider.family<List<Transaction>, MonthKey>(
      (ref, month) => ref
          .watch(transactionRepositoryProvider)
          .transactionsForMonth(month.year, month.month),
    );

// The aggregate queries below (totals / category split / budget-vs-spent)
// return Futures, not Streams - TransactionRepository/BudgetRepository have
// no watching variant of them. Each one also `ref.watch`es the plain
// transactionsForMonthProvider stream purely so it re-fetches whenever the
// transactions table changes (drift's own dependency tracking is what
// makes that stream reactive in the first place), which keeps these live
// without duplicating any aggregation logic client-side.

final totalSpentForMonthProvider = FutureProvider.family<int, MonthKey>((
  ref,
  month,
) async {
  ref.watch(transactionsForMonthProvider(month));
  return ref
      .watch(transactionRepositoryProvider)
      .totalSpentForMonth(month.year, month.month);
});

final totalIncomeForMonthProvider = FutureProvider.family<int, MonthKey>((
  ref,
  month,
) async {
  ref.watch(transactionsForMonthProvider(month));
  return ref
      .watch(transactionRepositoryProvider)
      .totalIncomeForMonth(month.year, month.month);
});

/// Per-day expense totals for [month] (index 0 = the 1st), oldest first -
/// backs the Analytics calendar heatmap.
final dailySpendForMonthProvider = FutureProvider.family<List<int>, MonthKey>((
  ref,
  month,
) async {
  ref.watch(transactionsForMonthProvider(month));
  return ref
      .watch(transactionRepositoryProvider)
      .dailySpendForMonth(month.year, month.month);
});

final spendByCategoryForMonthProvider =
    FutureProvider.family<List<CategorySpend>, MonthKey>((ref, month) async {
      ref.watch(transactionsForMonthProvider(month));
      return ref
          .watch(transactionRepositoryProvider)
          .spendByCategoryForMonth(month.year, month.month);
    });

final budgetVsSpentForMonthProvider =
    FutureProvider.family<List<BudgetVsSpent>, MonthKey>((ref, month) async {
      ref.watch(transactionsForMonthProvider(month));
      ref.watch(budgetsProvider);
      return ref
          .watch(budgetRepositoryProvider)
          .budgetVsSpentForMonth(month.year, month.month);
    });

/// A trailing window of per-month totals ending at [endMonth] (inclusive),
/// for one [TransactionType]. Backs the Analytics trend chart; `months`
/// defaults to 6 to match the wireframe.
typedef TrendKey = ({MonthKey endMonth, TransactionType type, int months});

final monthlyTotalsProvider = FutureProvider.family<List<MonthSpend>, TrendKey>(
  (ref, key) async {
    // The trend spans several months, so no month-scoped stream covers it:
    // re-run on any write to the table.
    ref.watch(transactionsRevisionProvider);
    return ref
        .watch(transactionRepositoryProvider)
        .monthlyTotals(
          key.endMonth.year,
          key.endMonth.month,
          key.type,
          months: key.months,
        );
  },
);
