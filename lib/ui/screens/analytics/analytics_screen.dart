import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../../utils/clock.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/type.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/calendar_heatmap.dart';
import '../../widgets/category_donut.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/monthly_trend_bars.dart';
import '../../widgets/pressable_scale.dart';
import '../../widgets/progress_bar.dart';

enum _AnalyticsView { charts, calendar }

/// Analytics: a Charts view (6-month trend, 2 stat tiles, category
/// breakdown - switched between Spending and Income by the small toggle in the
/// trend card's header) and a Calendar view (a spend heatmap), switched by the
/// one segmented control at the top.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  TransactionType _type = TransactionType.expense;
  _AnalyticsView _view = _AnalyticsView.charts;

  @override
  Widget build(BuildContext context) {
    final month = ref.watch(selectedMonthProvider);
    final currency = ref.watch(activeCurrencyProvider);
    final totalAsync = _type == TransactionType.expense
        ? ref.watch(totalSpentForMonthProvider(month))
        : ref.watch(totalIncomeForMonthProvider(month));
    // Whole-app emptiness (not just this month's) - a quiet current month
    // for an otherwise active account should still show its real trend/
    // stats, not a blanket "not enough data" placeholder.
    // One aggregate read (the oldest date), not every row.
    final earliest = ref.watch(earliestMonthProvider);
    final hasNoDataAtAll = earliest.hasValue && earliest.value == null;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Insights'),
      ),
      // Not the bottom: the nav bar's glass sits over the scroll end.
      body: SafeArea(
        bottom: false,
        child: hasNoDataAtAll
            ? Center(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    32,
                    32,
                    32,
                    32 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: const EmptyState(
                    icon: Icons.insights_outlined,
                    title: 'Not enough data yet',
                  ),
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  16 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  _ViewToggle(
                    view: _view,
                    onChanged: (v) => setState(() => _view = v),
                  ),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _view == _AnalyticsView.calendar
                        ? const _CalendarSection(key: ValueKey('calendar'))
                        : Column(
                            key: const ValueKey('charts'),
                            children: [
                              // Outside the keyed switcher below, so the
                              // Spending/Income toggle in its header does not
                              // fade out and back in with the content.
                              _TrendCard(
                                month: month,
                                type: _type,
                                onTypeChanged: (t) => setState(() => _type = t),
                              ),
                              const SizedBox(height: 12),
                              // Keyed by _type so switching Spending/Income
                              // eases the stats and category breakdown in
                              // together instead of jump-cutting.
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: Column(
                                  key: ValueKey(_type),
                                  children: [
                                    _StatTilesRow(month: month, type: _type),
                                    _SectionHeader(
                                      title: 'By category',
                                      trailing: formatRupees(
                                        totalAsync.value ?? 0,
                                        currency: currency,
                                      ),
                                    ),
                                    _CategoryBreakdownCard(
                                      month: month,
                                      type: _type,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  final _AnalyticsView view;
  final ValueChanged<_AnalyticsView> onChanged;

  const _ViewToggle({required this.view, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _Segment(
              label: 'Charts',
              selected: view == _AnalyticsView.charts,
              onTap: () => onChanged(_AnalyticsView.charts),
            ),
          ),
          Expanded(
            child: _Segment(
              label: 'Calendar',
              selected: view == _AnalyticsView.calendar,
              onTap: () => onChanged(_AnalyticsView.calendar),
            ),
          ),
        ],
      ),
    );
  }
}

/// The compact Spending | Income switch in the trend card header. Each pill is
/// drawn 32dp tall inside a 48dp-tall tap target.
class _KindToggle extends StatelessWidget {
  final TransactionType type;
  final ValueChanged<TransactionType> onChanged;

  const _KindToggle({required this.type, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _KindPill(
          key: const ValueKey('insights-kind-spending'),
          label: 'Spending',
          selected: type == TransactionType.expense,
          onTap: () => onChanged(TransactionType.expense),
        ),
        _KindPill(
          key: const ValueKey('insights-kind-income'),
          label: 'Income',
          selected: type == TransactionType.income,
          onTap: () => onChanged(TransactionType.income),
        ),
      ],
    );
  }
}

class _KindPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _KindPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              // Quieter than the lime Charts | Calendar control above it, so
              // the two never compete: a filled pill against plain text.
              decoration: BoxDecoration(
                color: selected ? colors.card2 : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected ? colors.line : Colors.transparent,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  color: selected ? colors.ink : colors.ink3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // The tap target is the full 48dp; the drawn pill is 44 inside it.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? colors.brand : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? colors.brandOn : colors.ink2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TrendCard extends ConsumerWidget {
  final MonthKey month;
  final TransactionType type;
  final ValueChanged<TransactionType> onTypeChanged;

  const _TrendCard({
    required this.month,
    required this.type,
    required this.onTypeChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final trendAsync = ref.watch(
      monthlyTotalsProvider((endMonth: month, type: type, months: 6)),
    );

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  type == TransactionType.expense
                      ? 'Monthly spend'
                      : 'Monthly income',
                  style: AppType.caption.copyWith(color: colors.ink3),
                ),
              ),
              _KindToggle(type: type, onChanged: onTypeChanged),
            ],
          ),
          trendAsync.when(
            // Same height as the chart, so switching kind does not jump.
            loading: () => const SizedBox(
              height: MonthlyTrendBars.height,
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, st) => SizedBox(
              height: 90,
              child: Center(
                child: Text(
                  'Could not load trend',
                  style: TextStyle(color: colors.crit),
                ),
              ),
            ),
            data: (months) => MonthlyTrendBars(
              months: months,
              currency: currency,
              type: type,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTilesRow extends ConsumerWidget {
  final MonthKey month;
  final TransactionType type;

  const _StatTilesRow({required this.month, required this.type});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final txAsync = ref.watch(transactionsForMonthProvider(month));
    ref.watch(todayProvider); // the daily average moves at midnight

    return txAsync.when(
      loading: () => const SizedBox(
        height: 66,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (err, st) => SizedBox(
        height: 40,
        child: Center(
          child: Text(
            'Could not load stats',
            style: TextStyle(color: colors.crit),
          ),
        ),
      ),
      data: (all) {
        final matching = all.where((t) => t.type == type).toList();
        final total = matching.fold<int>(0, (sum, t) => sum + t.amountPaise);

        final now = appNow();
        final isCurrentMonth =
            month.year == now.year && month.month == now.month;
        final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
        final daysElapsed = isCurrentMonth ? now.day : daysInMonth;
        final dailyAvg = daysElapsed > 0 ? total ~/ daysElapsed : 0;
        final biggest = matching.isEmpty
            ? 0
            : matching.map((t) => t.amountPaise).reduce(math.max);

        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: _StatTile(
                  label: 'Daily avg',
                  value: formatRupees(dailyAvg, currency: currency),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatTile(
                  label: type == TransactionType.expense
                      ? 'Biggest spend'
                      : 'Biggest income',
                  value: formatRupees(biggest, currency: currency),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;

  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.line2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppType.caption.copyWith(color: colors.ink3)),
          const SizedBox(height: 4),
          Text(
            value,
            style: tabularFigures(
              TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: colors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String trailing;

  const _SectionHeader({required this.title, required this.trailing});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: colors.ink,
            ),
          ),
          Text(
            trailing,
            style: tabularFigures(
              TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.ink2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryBreakdownCard extends ConsumerWidget {
  final MonthKey month;
  final TransactionType type;

  const _CategoryBreakdownCard({required this.month, required this.type});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);

    if (type == TransactionType.expense) {
      final spendAsync = ref.watch(spendByCategoryForMonthProvider(month));
      return spendAsync.when(
        loading: () => const _Card(
          child: SizedBox(
            height: 90,
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
        error: (err, st) => _Card(
          child: SizedBox(
            height: 60,
            child: Center(
              child: Text(
                'Could not load categories',
                style: TextStyle(color: colors.crit),
              ),
            ),
          ),
        ),
        data: (spend) => Column(
          children: [
            if (spend.isNotEmpty) ...[
              CategoryDonutCard(spend: spend, currency: currency),
              const SizedBox(height: 12),
            ],
            _CategoryBars(rows: spend, colors: colors, currency: currency),
          ],
        ),
      );
    }

    // Income has no dedicated repo query (spendByCategoryForMonth is
    // expense-only by design) - it's a pure regrouping of data the two
    // already-watched providers below fetch, not worth a new repo method.
    final txAsync = ref.watch(transactionsForMonthProvider(month));
    final categoriesAsync = ref.watch(categoriesProvider);
    final stillLoading =
        (txAsync.isLoading && !txAsync.hasValue) ||
        (categoriesAsync.isLoading && !categoriesAsync.hasValue);
    if (stillLoading) {
      return const _Card(
        child: SizedBox(
          height: 90,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final categoriesById = {
      for (final c in categoriesAsync.value ?? const <Category>[]) c.id: c,
    };
    final totals = <int, int>{};
    for (final t in txAsync.value ?? const <Transaction>[]) {
      if (t.type != TransactionType.income) continue;
      totals.update(
        t.categoryId,
        (v) => v + t.amountPaise,
        ifAbsent: () => t.amountPaise,
      );
    }
    final rows = [
      for (final entry in totals.entries)
        if (categoriesById[entry.key] != null)
          CategorySpend(
            categoryId: entry.key,
            categoryName: categoriesById[entry.key]!.name,
            categoryColor: categoriesById[entry.key]!.color,
            totalPaise: entry.value,
          ),
    ]..sort((a, b) => b.totalPaise.compareTo(a.totalPaise));

    return _CategoryBars(rows: rows, colors: colors, currency: currency);
  }
}

class _CategoryBars extends StatelessWidget {
  final List<CategorySpend> rows;
  final StaxColors colors;
  final Currency currency;

  const _CategoryBars({
    required this.rows,
    required this.colors,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return _Card(
        child: SizedBox(
          height: 60,
          child: Center(
            child: Text(
              'Nothing here yet',
              style: TextStyle(color: colors.ink3, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      );
    }

    final maxValue = rows.fold<int>(0, (m, s) => math.max(m, s.totalPaise));
    return _Card(
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
              child: _CategoryBarRow(
                spend: rows[i],
                fraction: maxValue > 0 ? rows[i].totalPaise / maxValue : 0,
                colors: colors,
                currency: currency,
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryBarRow extends StatelessWidget {
  final CategorySpend spend;
  final double fraction;
  final StaxColors colors;
  final Currency currency;

  const _CategoryBarRow({
    required this.spend,
    required this.fraction,
    required this.colors,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final visual = categoryVisualForNameAndColor(
      spend.categoryName,
      spend.categoryColor,
      colors,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: visual.color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                spend.categoryName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
              ),
            ),
            Text(
              formatRupees(spend.totalPaise, currency: currency),
              style: tabularFigures(
                TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.ink2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ProgressBar(
          fraction: fraction,
          color: visual.color,
          trackColor: colors.card2,
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.line2),
      ),
      child: child,
    );
  }
}

/// The Calendar view: a month heatmap with its own prev/next month nav. It
/// pages [selectedMonthProvider], so it moves the month Home, Budgets and
/// the Charts view are showing too.
class _CalendarSection extends ConsumerStatefulWidget {
  const _CalendarSection({super.key});

  @override
  ConsumerState<_CalendarSection> createState() => _CalendarSectionState();
}

class _CalendarSectionState extends ConsumerState<_CalendarSection> {
  MonthKey get _month => ref.read(selectedMonthProvider);

  void _shiftMonth(int delta) =>
      ref.read(selectedMonthProvider.notifier).shift(delta);

  void _openDay(int day) {
    final date = DateTime(_month.year, _month.month, day);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DayTransactionsSheet(day: date),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final month = ref.watch(selectedMonthProvider);
    final dailyAsync = ref.watch(dailySpendForMonthProvider(month));
    final bounds = ref.watch(monthBoundsProvider);
    // Nothing before the first transaction, and no data for a month that
    // hasn't happened yet.
    final canGoBack = compareMonths(month, bounds.min) > 0;
    final canGoForward = compareMonths(month, bounds.max) < 0;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _MonthNavHeader(
            month: month,
            canGoBack: canGoBack,
            canGoForward: canGoForward,
            onPrev: () => _shiftMonth(-1),
            onNext: () => _shiftMonth(1),
          ),
          const SizedBox(height: 14),
          dailyAsync.when(
            loading: () => const SizedBox(
              height: 240,
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, st) => SizedBox(
              height: 90,
              child: Center(
                child: Text(
                  'Could not load calendar',
                  style: TextStyle(color: colors.crit),
                ),
              ),
            ),
            data: (daily) => CalendarHeatmap(
              year: month.year,
              month: month.month,
              dailySpendPaise: daily,
              currency: ref.watch(activeCurrencyProvider),
              onDayTap: _openDay,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthNavHeader extends StatelessWidget {
  final MonthKey month;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _MonthNavHeader({
    required this.month,
    required this.canGoBack,
    required this.canGoForward,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _NavButton(
          key: const ValueKey('heatmap-nav-prev'),
          icon: Icons.chevron_left,
          label: 'Previous month',
          onTap: canGoBack ? onPrev : null,
        ),
        Text(
          '${monthFullName(month.month)} ${month.year}',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: colors.ink,
          ),
        ),
        _NavButton(
          key: const ValueKey('heatmap-nav-next'),
          icon: Icons.chevron_right,
          label: 'Next month',
          onTap: canGoForward ? onNext : null,
        ),
      ],
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _NavButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onTap != null;
    // The drawn button stays 32dp; the outer 48dp box is its tap target.
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: PressableScale(
              child: Material(
                color: colors.card2,
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: onTap,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      icon,
                      size: 20,
                      color: enabled
                          ? colors.ink2
                          : colors.ink3.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet listing every transaction on one day, in the same row
/// style as the Transactions screen. Read-only - no edit/delete here.
class _DayTransactionsSheet extends ConsumerWidget {
  final DateTime day;

  const _DayTransactionsSheet({required this.day});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final month = (year: day.year, month: day.month);
    final txAsync = ref.watch(transactionsForMonthProvider(month));
    final categoriesAsync = ref.watch(categoriesProvider);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Text(
                formatDayHeader(day),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
            ),
            Flexible(
              child: txAsync.when(
                loading: () => const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (err, st) => SizedBox(
                  height: 90,
                  child: Center(
                    child: Text(
                      'Could not load transactions',
                      style: TextStyle(color: colors.crit),
                    ),
                  ),
                ),
                data: (all) {
                  final dayTx = all
                      .where(
                        (t) =>
                            t.occurredAt.year == day.year &&
                            t.occurredAt.month == day.month &&
                            t.occurredAt.day == day.day,
                      )
                      .toList();
                  if (dayTx.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 32),
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'No spending this day',
                      ),
                    );
                  }

                  final categoriesById = {
                    for (final c in categoriesAsync.value ?? const <Category>[])
                      c.id: c,
                  };

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    shrinkWrap: true,
                    itemCount: dayTx.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: colors.line2),
                    itemBuilder: (context, i) => _DayTxnRow(
                      transaction: dayTx[i],
                      category: categoriesById[dayTx[i].categoryId],
                      currency: currency,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A read-only row mirroring TransactionsScreen's row style (icon bubble +
/// title/category + signed amount), for the day-detail sheet above.
class _DayTxnRow extends StatelessWidget {
  final Transaction transaction;
  final Category? category;
  final Currency currency;

  const _DayTxnRow({
    required this.transaction,
    this.category,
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
    final title = transaction.payee?.trim().isNotEmpty == true
        ? transaction.payee!
        : (category?.name ?? (isIncome ? 'Income' : 'Expense'));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          CategoryIconBubble(icon: visual.icon, color: visual.color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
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
                if (category != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      category!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.ink3),
                    ),
                  ),
              ],
            ),
          ),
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
    );
  }
}
