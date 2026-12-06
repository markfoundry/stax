import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/transaction_repository.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/receipt_scan/receipt_store.dart';

import '../../../state/backup_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/choice_pill.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/month_switcher.dart';
import '../add/add_screen.dart';
import '../pending/pending_screen.dart';
import 'transaction_filter_sheet.dart';
import 'transaction_filters.dart';
import '../../theme/motion.dart';

enum _TxnFilter { all, expense, income }

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  _TxnFilter _filter = _TxnFilter.all;
  TransactionFilters _filters = TransactionFilters.empty;

  /// The list shows the month [selectedMonthProvider] holds (the one Home,
  /// Insights and Budgets share) unless this is on. Session-only, like the
  /// filters: a fresh visit starts on the current month.
  bool _allTime = false;

  /// Ids swiped-to-delete but not yet reflected by the transactions stream
  /// (the delete is async). Filtered out immediately so the row disappears
  /// on the same frame as the swipe, rather than racing the drift stream -
  /// leaving a dismissed row in the tree until then would trip Dismissible's
  /// "still part of the tree" assertion. Pruned once the stream drops the
  /// row, or right away if the delete fails.
  final _pendingDeleteIds = <int>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openEdit(Transaction transaction) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AddScreen(editing: transaction)));
  }

  /// Swiping a row deletes it at once (no confirm dialog) and offers a
  /// "Deleted - Undo" snackbar for 5 seconds.
  ///
  /// With several quick deletes, only the newest snackbar is ever on screen:
  /// it replaces the previous one, and an Undo exists only while its own
  /// snackbar is visible. So an earlier delete becomes final the moment a
  /// newer one replaces its snackbar, or when its 5 seconds run out. The Undo
  /// closure holds the repository and the snapshot, never `ref`, so it still
  /// works if this screen has been disposed by then; the list picks the row
  /// back up from the database stream, wherever it now sorts.
  Future<void> _deleteTransaction(Transaction transaction) async {
    final repo = ref.read(transactionRepositoryProvider);
    final db = ref.read(databaseProvider);
    final openReceipts = ref.read(receiptStoreProvider);
    final messenger = ScaffoldMessenger.of(context);
    final screenReader = MediaQuery.accessibleNavigationOf(context);
    final category = ref
        .read(categoriesProvider)
        .value
        ?.where((c) => c.id == transaction.categoryId)
        .firstOrNull;
    final label = _txnTitle(transaction, category);

    setState(() => _pendingDeleteIds.add(transaction.id));
    final DeletedTransaction? deleted;
    try {
      deleted = await repo.deleteForUndo(transaction.id);
    } catch (_) {
      // The row is still in the DB: un-hide it so this screen agrees with
      // Home and Analytics, which keep counting it. Wait out a frame first so
      // the dismissed row leaves the tree before it comes back, otherwise
      // the same Dismissible element is reused and asserts.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      setState(() => _pendingDeleteIds.remove(transaction.id));
      Haptics.error();
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete that entry')),
      );
      return;
    }
    // Already gone (deleted elsewhere): nothing to undo.
    if (deleted == null) return;
    final undoable = deleted;
    Haptics.medium();

    messenger.removeCurrentSnackBar();
    final snackBar = messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Deleted $label',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        duration: const Duration(seconds: 5),
        // An action keeps a snackbar up until tapped by default. Sighted
        // users get the 5s; a screen reader user, who needs longer to reach
        // Undo, keeps it until they act.
        persist: screenReader,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _undoDelete(messenger, repo, undoable),
        ),
      ),
    );
    // Once Undo is off the table the delete is final, and the entry's
    // receipt image goes with it. Holds no `ref`, like Undo, so it still
    // runs if this screen is gone by then.
    final receiptPath = undoable.transaction.receiptPath;
    if (receiptPath != null) {
      unawaited(
        snackBar.closed.then((reason) async {
          if (reason == SnackBarClosedReason.action) return;
          try {
            await deleteReceiptIfUnused(await openReceipts(), db, receiptPath);
          } catch (e) {
            debugPrint('_deleteTransaction: receipt kept (${e.runtimeType})');
          }
        }),
      );
    }
  }

  Future<void> _undoDelete(
    ScaffoldMessengerState messenger,
    TransactionRepository repo,
    DeletedTransaction deleted,
  ) async {
    var restored = false;
    try {
      restored = await repo.restoreDeleted(deleted);
    } catch (_) {
      // Reported below, same as a refused restore.
    }
    if (!restored) {
      Haptics.error();
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not restore that entry')),
      );
      return;
    }
    Haptics.success();
    // If the stream never showed the row gone, it would stay hidden.
    _pendingDeleteIds.remove(deleted.transaction.id);
    if (mounted) setState(() {});
  }

  Future<void> _openFilterSheet(
    List<Category> categories,
    List<Account> accounts,
    List<Tag> tags,
  ) async {
    final result = await showTransactionFilterSheet(
      context,
      current: _filters,
      categories: categories,
      accounts: accounts,
      tags: tags,
    );
    if (result != null && mounted) setState(() => _filters = result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final categoriesAsync = ref.watch(categoriesProvider);
    final accountsAsync = ref.watch(accountsProvider);
    final tagsByTransaction = ref.watch(tagsByTransactionProvider);
    final allTags = ref.watch(tagsProvider);
    final currency = ref.watch(activeCurrencyProvider);
    final selectedMonth = ref.watch(selectedMonthProvider);
    final currentYear = ref.watch(currentMonthProvider).year;
    // A date range from the filter sheet is its own scope and replaces the
    // month; All time drops the scope.
    final customRange = _filters.dateRange != null;
    final scopedMonth = _allTime || customRange ? null : selectedMonth;
    // Only the window on screen is read from the database: the month, the
    // filter's date range, or (All time) everything.
    final dateWindow = _filters.dateWindow;
    final TransactionWindow window = scopedMonth != null
        ? (
            from: DateTime(scopedMonth.year, scopedMonth.month),
            toExclusive: DateTime(scopedMonth.year, scopedMonth.month + 1),
          )
        : (from: dateWindow?.from, toExclusive: dateWindow?.toExclusive);
    final windowAsync = ref.watch(transactionsInWindowProvider(window));
    // "Nothing here yet" is about the whole table, not this window.
    final hasNoTransactions = ref.watch(
      earliestMonthProvider.select((e) => e.hasValue && e.value == null),
    );
    final monthLabel = scopedMonth == null
        ? null
        : formatMonthLabel(
            scopedMonth.year,
            scopedMonth.month,
            currentYear: currentYear,
          );

    return Scaffold(
      appBar: AppBar(
        // Tab root: never a back arrow, even if a route sits under the shell.
        automaticallyImplyLeading: false,
        title: const Text('Activity'),
        actions: [
          IconButton(
            tooltip: 'Filter',
            onPressed: () => _openFilterSheet(
              categoriesAsync.value ?? const [],
              accountsAsync.value ?? const [],
              allTags.value ?? const [],
            ),
            icon: Badge(
              isLabelVisible: _filters.isActive,
              label: Text('${_filters.activeGroupCount}'),
              child: const Icon(Icons.tune),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
              child: MonthSwitcher(
                key: const ValueKey('txn-month-switcher'),
                enabled: scopedMonth != null,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: PendingReviewCard(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value.trim()),
              decoration: InputDecoration(
                hintText: 'Search payee, note or category',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (type, label) in [
                        (_TxnFilter.all, 'All'),
                        (_TxnFilter.expense, 'Expense'),
                        (_TxnFilter.income, 'Income'),
                      ])
                        ChoicePill(
                          key: ValueKey('txn-type-chip-${type.name}'),
                          selected: _filter == type,
                          semanticLabel: label,
                          onTap: () => setState(() => _filter = type),
                          child: _PillLabel(label, selected: _filter == type),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Drops the month scope; the month controls above grey out.
                ChoicePill(
                  key: const ValueKey('txn-all-time-chip'),
                  selected: _allTime && !customRange,
                  semanticLabel: 'All time',
                  onTap: () => setState(() => _allTime = !_allTime),
                  child: _PillLabel(
                    'All time',
                    selected: _allTime && !customRange,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: windowAsync.when(
              // Paging to another month keeps the old rows up until the new
              // ones land, instead of flashing a spinner.
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, st) => Center(
                child: Text(
                  'Could not load transactions',
                  style: TextStyle(color: colors.crit),
                ),
              ),
              data: (rawAll) {
                final categoriesById = {
                  for (final c in categoriesAsync.value ?? const <Category>[])
                    c.id: c,
                };
                final accountsById = {
                  for (final a in accountsAsync.value ?? const <Account>[])
                    a.id: a,
                };

                // Hide anything mid-delete immediately rather than waiting
                // for the drift stream to catch up (see _pendingDeleteIds).
                final all = rawAll
                    .where((t) => !_pendingDeleteIds.contains(t.id))
                    .toList();
                // Once the stream has dropped a row it no longer needs hiding.
                if (_pendingDeleteIds.isNotEmpty) {
                  final liveIds = {for (final t in rawAll) t.id};
                  _pendingDeleteIds.retainWhere(liveIds.contains);
                }

                final filtered = all.where((t) {
                  if (!_filters.matches(t, tagsByTransaction)) return false;
                  final matchesFilter = switch (_filter) {
                    _TxnFilter.all => true,
                    _TxnFilter.expense => t.type == TransactionType.expense,
                    _TxnFilter.income => t.type == TransactionType.income,
                  };
                  if (!matchesFilter) return false;
                  if (_query.isEmpty) return true;
                  final q = _query.toLowerCase();
                  final category = categoriesById[t.categoryId];
                  return (t.payee?.toLowerCase().contains(q) ?? false) ||
                      (t.note?.toLowerCase().contains(q) ?? false) ||
                      (category?.name.toLowerCase().contains(q) ?? false);
                }).toList();

                // The summary card adds up exactly the rows listed below, and
                // its label says what narrowed them.
                final spentTotal = filtered
                    .where((t) => t.type == TransactionType.expense)
                    .fold<int>(0, (sum, t) => sum + t.amountPaise);
                final receivedTotal = filtered
                    .where((t) => t.type == TransactionType.income)
                    .fold<int>(0, (sum, t) => sum + t.amountPaise);
                final scopeLabel = summaryScopeLabel(
                  _filters,
                  typeChip: _filter != _TxnFilter.all,
                  searching: _query.isNotEmpty,
                  monthLabel: monthLabel,
                );
                final narrowed =
                    _query.isNotEmpty ||
                    _filter != _TxnFilter.all ||
                    _filters.isActive;

                final groups = <DateTime, List<Transaction>>{};
                for (final t in filtered) {
                  final day = DateTime(
                    t.occurredAt.year,
                    t.occurredAt.month,
                    t.occurredAt.day,
                  );
                  groups.putIfAbsent(day, () => []).add(t);
                }

                final days = groups.keys.toList(growable: false);

                // Keyed by filter and month only (not the search query) so
                // tapping All/Expense/Income or paging a month eases the new
                // list in, but typing in the search box still updates every
                // keystroke instantly.
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  // Built lazily, one day card at a time: a long history
                  // under All time only ever builds the days on screen.
                  child: ListView.builder(
                    key: ValueKey((_filter, scopedMonth)),
                    // The bottom inset is the nav bar: rows scroll under it.
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    // The summary, then one card per day (or the empty note).
                    itemCount: 1 + (days.isEmpty ? 1 : days.length),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _SummaryStrip(
                          scope: scopeLabel,
                          spent: spentTotal,
                          received: receivedTotal,
                          currency: currency,
                        );
                      }
                      if (days.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: all.isEmpty && hasNoTransactions
                                ? const EmptyState(
                                    icon: Icons.receipt_long_outlined,
                                    title: 'Nothing here yet',
                                  )
                                : Text(
                                    monthLabel != null && !narrowed
                                        ? 'Nothing in $monthLabel'
                                        : 'No transactions match your '
                                              'search',
                                    style: TextStyle(
                                      color: colors.ink3,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        );
                      }
                      // Each day group brings its own top gap.
                      final day = days[index - 1];
                      return _DayGroup(
                        key: ValueKey(day),
                        day: day,
                        transactions: groups[day]!,
                        categoriesById: categoriesById,
                        accountsById: accountsById,
                        tagsByTransaction: tagsByTransaction,
                        onTapTransaction: _openEdit,
                        onDeleteTransaction: _deleteTransaction,
                        currency: currency,
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  /// What the two totals cover ("All time", "Nov 1 - 28", "3 filters").
  final String scope;
  final int spent;
  final int received;
  final Currency currency;

  const _SummaryStrip({
    required this.scope,
    required this.spent,
    required this.received,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spentText = formatRupees(spent, currency: currency);
    final receivedText = formatRupees(received, currency: currency);
    return Semantics(
      container: true,
      label: '$scope. Spent $spentText, received $receivedText',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.line2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              scope,
              key: const ValueKey('txn-summary-scope'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.ink2,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('Spent', colors),
                      const SizedBox(height: 3),
                      Text(
                        spentText,
                        style: tabularFigures(
                          TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: colors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _label('Received', colors),
                    const SizedBox(height: 3),
                    Text(
                      receivedText,
                      style: tabularFigures(
                        TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: colors.goodInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text, StaxColors colors) => Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
      color: colors.ink3,
    ),
  );
}

class _DayGroup extends StatelessWidget {
  final DateTime day;
  final List<Transaction> transactions;
  final Map<int, Category> categoriesById;
  final Map<int, Account> accountsById;
  final Map<int, List<Tag>> tagsByTransaction;
  final ValueChanged<Transaction> onTapTransaction;
  final ValueChanged<Transaction> onDeleteTransaction;
  final Currency currency;

  const _DayGroup({
    super.key,
    required this.day,
    required this.transactions,
    required this.categoriesById,
    required this.accountsById,
    required this.tagsByTransaction,
    required this.onTapTransaction,
    required this.onDeleteTransaction,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    var net = 0;
    for (final t in transactions) {
      net += t.type == TransactionType.income ? t.amountPaise : -t.amountPaise;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    formatDayHeader(day),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.ink2,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatSignedRupees(
                    net.abs(),
                    isIncome: net >= 0,
                    currency: currency,
                  ),
                  style: tabularFigures(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.ink3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Container(
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.line2),
            ),
            child: Column(
              children: [
                for (var i = 0; i < transactions.length; i++)
                  Column(
                    children: [
                      if (i > 0) Divider(height: 1, color: colors.line2),
                      _DismissibleTxnRow(
                        transaction: transactions[i],
                        category: categoriesById[transactions[i].categoryId],
                        account: transactions[i].accountId == null
                            ? null
                            : accountsById[transactions[i].accountId],
                        tags: tagsByTransaction[transactions[i].id] ?? const [],
                        onTap: () => onTapTransaction(transactions[i]),
                        onDelete: () => onDeleteTransaction(transactions[i]),
                        currency: currency,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Row height floor: compact, and well over the 48dp tap-target minimum.
const _rowMinHeight = 56.0;

/// What a transaction is called in the list and in "Deleted ..." messages.
String _txnTitle(Transaction t, Category? category) {
  if (t.payee?.trim().isNotEmpty == true) return t.payee!;
  return category?.name ??
      (t.type == TransactionType.income ? 'Income' : 'Expense');
}

/// Wraps a [_TxnRow] with tap-to-edit and swipe-to-delete (a left swipe
/// reveals the red delete affordance; releasing past the threshold deletes
/// the row at once and the screen offers Undo). Screen readers get the same
/// delete as a custom "Delete" action, since a swipe is hard to make there.
class _DismissibleTxnRow extends StatelessWidget {
  final Transaction transaction;
  final Category? category;
  final Account? account;
  final List<Tag> tags;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final Currency currency;

  const _DismissibleTxnRow({
    required this.transaction,
    required this.category,
    required this.account,
    required this.tags,
    required this.onTap,
    required this.onDelete,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Dismissible(
      key: ValueKey('txn-${transaction.id}'),
      direction: DismissDirection.endToStart,
      // A tick the moment the swipe has gone far enough to delete.
      onUpdate: (details) {
        if (details.reached && !details.previousReached) Haptics.light();
      },
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        color: colors.critSoft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Delete',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: colors.crit,
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.delete_outline, color: colors.crit),
          ],
        ),
      ),
      child: Semantics(
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Delete'): onDelete,
        },
        child: _TxnRow(
          transaction: transaction,
          category: category,
          account: account,
          tags: tags,
          onTap: onTap,
          currency: currency,
        ),
      ),
    );
  }
}

class _TxnRow extends StatelessWidget {
  final Transaction transaction;
  final Category? category;
  final Account? account;
  final List<Tag> tags;
  final VoidCallback onTap;
  final Currency currency;

  const _TxnRow({
    required this.transaction,
    this.category,
    this.account,
    this.tags = const [],
    required this.onTap,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isIncome = transaction.type == TransactionType.income;
    final visual = isIncome
        ? CategoryVisual(color: colors.good, icon: Icons.arrow_downward_rounded)
        : (category != null
              ? categoryVisual(category!, colors)
              : CategoryVisual(
                  color: colors.categories.other,
                  icon: Icons.category,
                ));

    final title = _txnTitle(transaction, category);
    final subtitleParts = [
      if (category != null) category!.name,
      if (account != null) account!.name,
      // So a budget that looks short of an expense has an answer in the list.
      if (transaction.excludeFromBudget) 'Outside budget',
    ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          key: ValueKey('txn-row-${transaction.id}'),
          constraints: const BoxConstraints(minHeight: _rowMinHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  CategoryIconBubble(
                    icon: visual.icon,
                    color: visual.color,
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.ink,
                          ),
                        ),
                        if (subtitleParts.isNotEmpty)
                          Text(
                            subtitleParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.ink3),
                          ),
                        if (tags.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: _RowTagChips(tags: tags),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatSignedRupees(
                      transaction.amountPaise,
                      isIncome: isIncome,
                      currency: currency,
                    ),
                    style: tabularFigures(
                      TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: isIncome ? colors.goodInk : colors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tag pills under a row's subtitle: the first few, then "+N" for the
/// rest, so a heavily tagged row stays one line tall.
class _RowTagChips extends StatelessWidget {
  static const _shown = 3;

  final List<Tag> tags;

  const _RowTagChips({required this.tags});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final more = tags.length - _shown;
    return Wrap(
      spacing: 5,
      runSpacing: 3,
      children: [
        for (final tag in tags.take(_shown)) _RowTagChip(tag: tag),
        if (more > 0)
          Text(
            '+$more',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: colors.ink3,
            ),
          ),
      ],
    );
  }
}

/// A small, read-only tag pill for a transaction row - tinted in the tag's
/// own color, same "colored glyph/label on a tint" motif as
/// [CategoryIconBubble] but flat text instead of an icon.
class _RowTagChip extends StatelessWidget {
  final Tag tag;

  const _RowTagChip({required this.tag});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = colorFromHex(tag.color) ?? colors.categories.other;
    return Container(
      constraints: const BoxConstraints(maxWidth: 96),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: tintOnCard(color, colors.card),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        tag.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// The text of a [ChoicePill] on this screen, centred in the 48dp pill.
class _PillLabel extends StatelessWidget {
  final String text;
  final bool selected;

  const _PillLabel(this.text, {required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      widthFactor: 1,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: selected ? colors.brand : colors.ink2,
        ),
      ),
    );
  }
}
