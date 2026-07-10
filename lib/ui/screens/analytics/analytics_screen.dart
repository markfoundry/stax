import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/progress_bar.dart';

/// Analytics: a 6-month trend (indigo bars, current month highlighted
/// lime), 2 stat tiles, and a category breakdown - all switched between
/// Spending and Income by the segmented toggle at the top.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  TransactionType _type = TransactionType.expense;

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
    final allAsync = ref.watch(allTransactionsProvider);
    final hasNoDataAtAll = allAsync.hasValue && allAsync.value!.isEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Analytics')),
      body: SafeArea(
        child: hasNoDataAtAll
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: EmptyState(
                    icon: Icons.insights_outlined,
                    title: 'Not enough data yet',
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _KindToggle(
                    type: _type,
                    onChanged: (t) => setState(() => _type = t),
                  ),
                  const SizedBox(height: 14),
                  // Keyed by _type so switching Spending/Income eases the
                  // trend, stats and category breakdown in together instead
                  // of jump-cutting.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Column(
                      key: ValueKey(_type),
                      children: [
                        _TrendCard(month: month, type: _type),
                        const SizedBox(height: 12),
                        _StatTilesRow(month: month, type: _type),
                        _SectionHeader(
                          title: 'By category',
                          trailing: formatRupees(
                            totalAsync.value ?? 0,
                            currency: currency,
                          ),
                        ),
                        _CategoryBreakdownCard(month: month, type: _type),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _KindToggle extends StatelessWidget {
  final TransactionType type;
  final ValueChanged<TransactionType> onChanged;

  const _KindToggle({required this.type, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _Segment(
              label: 'Spending',
              selected: type == TransactionType.expense,
              onTap: () => onChanged(TransactionType.expense),
            ),
          ),
          Expanded(
            child: _Segment(
              label: 'Income',
              selected: type == TransactionType.income,
              onTap: () => onChanged(TransactionType.income),
            ),
          ),
        ],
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
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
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
    );
  }
}

class _TrendCard extends ConsumerWidget {
  final MonthKey month;
  final TransactionType type;

  const _TrendCard({required this.month, required this.type});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final trendAsync = ref.watch(
      monthlyTotalsProvider((endMonth: month, type: type, months: 6)),
    );

    return _Card(
      child: trendAsync.when(
        loading: () => const SizedBox(
          height: 160,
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
        data: (months) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              type == TransactionType.expense
                  ? 'MONTHLY SPEND'
                  : 'MONTHLY INCOME',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: colors.ink3,
              ),
            ),
            _TrendBars(months: months, currency: currency),
          ],
        ),
      ),
    );
  }
}

class _TrendBars extends StatelessWidget {
  final List<MonthSpend> months;
  final Currency currency;

  static const chartHeight = 110.0;
  static const minBarHeight = 6.0;

  const _TrendBars({required this.months, required this.currency});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (months.isEmpty) return const SizedBox(height: chartHeight);

    final maxValue = months.fold<int>(0, (m, e) => math.max(m, e.totalPaise));
    final lastIndex = months.length - 1;

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < months.length; i++)
            Expanded(
              child: _TrendBar(
                month: months[i],
                isCurrent: i == lastIndex,
                heightFraction: maxValue > 0
                    ? months[i].totalPaise / maxValue
                    : 0,
                colors: colors,
                currency: currency,
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendBar extends StatelessWidget {
  final MonthSpend month;
  final bool isCurrent;
  final double heightFraction;
  final StaxColors colors;
  final Currency currency;

  const _TrendBar({
    required this.month,
    required this.isCurrent,
    required this.heightFraction,
    required this.colors,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final barHeight =
        _TrendBars.minBarHeight +
        heightFraction * (_TrendBars.chartHeight - _TrendBars.minBarHeight);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 16,
          child: isCurrent
              ? Center(
                  child: Text(
                    formatRupeesCompact(month.totalPaise, currency: currency),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                )
              : null,
        ),
        Container(
          height: barHeight,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: isCurrent
                ? colors.brand
                : colors.data.withValues(alpha: 0.42),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              topRight: Radius.circular(6),
              bottomLeft: Radius.circular(3),
              bottomRight: Radius.circular(3),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          monthShortName(month.month),
          style: TextStyle(
            fontSize: 11,
            fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
            color: isCurrent ? colors.brand : colors.ink3,
          ),
        ),
      ],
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

        final now = DateTime.now();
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
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: colors.ink3,
            ),
          ),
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
                color: colors.brand,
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
        data: (spend) =>
            _CategoryBars(rows: spend, colors: colors, currency: currency),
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
