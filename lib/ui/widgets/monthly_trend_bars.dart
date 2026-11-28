import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/utils/clock.dart';

import '../theme/app_theme.dart';
import '../utils/currency.dart';
import '../utils/formatters.dart';

/// The Insights monthly bar chart: one bar per month with its compact amount
/// above it ("₹4.2k", "₹1.1L") on every bar, the current month marked "so far"
/// (it is still filling, so it is not a drop against full months), and a tap
/// on any bar shows that month's exact amount under the chart.
class MonthlyTrendBars extends StatefulWidget {
  /// Oldest first; the last one is the month being viewed.
  final List<MonthSpend> months;
  final Currency currency;
  final TransactionType type;

  /// The date that decides which month is still partial; the app clock when
  /// null.
  final DateTime? now;

  /// Roughly the height the chart takes, for a same-size loading placeholder.
  static const height = 200.0;

  static const _barAreaHeight = 110.0;
  static const _minBarHeight = 6.0;
  static const _valueLabelHeight = 16.0;

  const MonthlyTrendBars({
    super.key,
    required this.months,
    required this.currency,
    required this.type,
    this.now,
  });

  @override
  State<MonthlyTrendBars> createState() => _MonthlyTrendBarsState();
}

class _MonthlyTrendBarsState extends State<MonthlyTrendBars> {
  int? _selected;

  @override
  void didUpdateWidget(MonthlyTrendBars old) {
    super.didUpdateWidget(old);
    // A different month window or kind: the old selection means nothing.
    if (old.type != widget.type || old.months.length != widget.months.length) {
      _selected = null;
    }
  }

  bool _isPartial(MonthSpend m) {
    final now = widget.now ?? appNow();
    return m.year == now.year && m.month == now.month;
  }

  void _toggle(int i) => setState(() => _selected = _selected == i ? null : i);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final months = widget.months;
    if (months.isEmpty) {
      return const SizedBox(height: MonthlyTrendBars._barAreaHeight);
    }

    final maxValue = months.fold<int>(0, (m, e) => math.max(m, e.totalPaise));
    final lastIndex = months.length - 1;
    final anyPartial = months.any(_isPartial);
    final selected = _selected;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < months.length; i++)
                Expanded(
                  child: _TrendBar(
                    key: ValueKey('trend-bar-$i'),
                    month: months[i],
                    isLatest: i == lastIndex,
                    isSelected: i == selected,
                    isPartial: _isPartial(months[i]),
                    reserveSoFarLine: anyPartial,
                    heightFraction: maxValue > 0
                        ? months[i].totalPaise / maxValue
                        : 0,
                    currency: widget.currency,
                    type: widget.type,
                    onTap: () => _toggle(i),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Semantics(
            liveRegion: true,
            child: Text(
              selected == null
                  ? 'Tap a bar for the exact amount'
                  : _detail(months[selected]),
              key: const ValueKey('trend-detail'),
              style: tabularFigures(
                TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected == null ? colors.ink3 : colors.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "November 2026 so far: ₹10,998".
  String _detail(MonthSpend m) {
    final name = '${monthFullName(m.month)} ${m.year}';
    return '$name${_isPartial(m) ? ' so far' : ''}: '
        '${formatRupees(m.totalPaise, currency: widget.currency)}';
  }
}

class _TrendBar extends StatelessWidget {
  final MonthSpend month;
  final bool isLatest;
  final bool isSelected;
  final bool isPartial;
  final bool reserveSoFarLine;
  final double heightFraction;
  final Currency currency;
  final TransactionType type;
  final VoidCallback onTap;

  const _TrendBar({
    super.key,
    required this.month,
    required this.isLatest,
    required this.isSelected,
    required this.isPartial,
    required this.reserveSoFarLine,
    required this.heightFraction,
    required this.currency,
    required this.type,
    required this.onTap,
  });

  /// "November, spent 10,998 rupees" ("November so far, ..." while partial).
  String get _spoken {
    final amount = formatRupees(
      month.totalPaise,
      currency: currency,
    ).replaceFirst(currency.symbol, '');
    final unit = currency.code == 'INR' ? 'rupees' : currency.code;
    final verb = type == TransactionType.expense ? 'spent' : 'earned';
    return '${monthFullName(month.month)}${isPartial ? ' so far' : ''}, '
        '$verb $amount $unit';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final barHeight =
        MonthlyTrendBars._minBarHeight +
        heightFraction *
            (MonthlyTrendBars._barAreaHeight - MonthlyTrendBars._minBarHeight);

    // The whole column is the tap target (well over 48dp tall), not just the
    // bar, which can be a few dp for a quiet month.
    return Semantics(
      button: true,
      selected: isSelected,
      label: _spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: MonthlyTrendBars._valueLabelHeight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatRupeesCompact(month.totalPaise, currency: currency),
                  maxLines: 1,
                  style: tabularFigures(
                    TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isLatest || isSelected ? colors.ink : colors.ink2,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              height: barHeight,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                // Trend bars are data (indigo); lime stays for actions only.
                color: isLatest ? colors.data : colors.dataPast,
                border: isSelected
                    ? Border.all(color: colors.ink, width: 1.5)
                    : null,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(6),
                  topRight: Radius.circular(6),
                  bottomLeft: Radius.circular(3),
                  bottomRight: Radius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              monthShortName(month.month),
              style: TextStyle(
                fontSize: 11,
                fontWeight: isLatest ? FontWeight.w700 : FontWeight.w600,
                color: isLatest ? colors.ink : colors.ink3,
              ),
            ),
            if (reserveSoFarLine)
              SizedBox(
                height: 14,
                child: isPartial
                    ? Text(
                        'so far',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: colors.ink3,
                        ),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}
