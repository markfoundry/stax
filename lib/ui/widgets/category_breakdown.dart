import 'package:flutter/material.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../theme/app_theme.dart';
import '../theme/category_visuals.dart';
import '../theme/motion.dart';
import '../theme/type.dart';
import '../utils/currency.dart';
import '../utils/formatters.dart';
import 'category_donut.dart';

/// One arc of the Home breakdown and its legend row: a category's spend in
/// its palette colour.
@immutable
class BreakdownSlice {
  final String label;
  final int paise;
  final Color color;

  const BreakdownSlice({
    required this.label,
    required this.paise,
    required this.color,
  });
}

/// What the last, neutral slice is called when it gathers more than one
/// category.
const kEverythingElse = 'Everything else';

/// The slices for "Where it went", largest first: the top [keep] hued
/// categories by spend, and the neutral ones (Other, Entertainment) plus any
/// hued ones past [keep] gathered into one neutral slice. A gathered slice
/// that holds a single category is just that category, in its own name and
/// colour, and sorts by amount like the rest; one that holds several is
/// "Everything else" and goes last. Colours come only from the category
/// palette, never a state role.
List<BreakdownSlice> breakdownSlices(
  List<CategorySpend> spend,
  StaxColors colors, {
  int keep = 6,
}) {
  final neutral = colors.categories.other;
  final hued = <(CategorySpend, Color)>[];
  final folded = <(CategorySpend, Color)>[];
  for (final s in spend) {
    if (s.totalPaise <= 0) continue;
    final color = categoryVisualForNameAndColor(
      s.categoryName,
      s.categoryColor,
      colors,
    ).color;
    (color == neutral ? folded : hued).add((s, color));
  }
  hued.sort((a, b) => b.$1.totalPaise.compareTo(a.$1.totalPaise));
  folded.addAll(hued.skip(keep));

  BreakdownSlice sliceOf((CategorySpend, Color) e) => BreakdownSlice(
    label: e.$1.categoryName,
    paise: e.$1.totalPaise,
    color: e.$2,
  );

  final slices = [...hued.take(keep).map(sliceOf)];
  if (folded.length == 1) {
    slices.add(sliceOf(folded.single));
    slices.sort((a, b) {
      final byAmount = b.paise.compareTo(a.paise);
      return byAmount != 0 ? byAmount : a.label.compareTo(b.label);
    });
  } else if (folded.isNotEmpty) {
    slices.add(
      BreakdownSlice(
        label: kEverythingElse,
        paise: folded.fold<int>(0, (sum, e) => sum + e.$1.totalPaise),
        color: neutral,
      ),
    );
  }
  return slices;
}

/// The Home "Where it went" chart: a donut with the month's total in the
/// middle and a legend beside it, one row per slice (colour dot, name, share,
/// amount). The legend is the readable part; the arcs sweep in once and again
/// whenever the slices change. On a narrow screen or at large text the legend
/// moves under the donut.
class CategoryBreakdown extends StatelessWidget {
  final List<BreakdownSlice> slices;
  final Currency currency;

  const CategoryBreakdown({
    super.key,
    required this.slices,
    required this.currency,
  });

  static const _gap = 16.0;

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<int>(0, (sum, s) => sum + s.paise);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 300 || textScale > 1.35;
        final size = stacked
            ? 168.0
            : (constraints.maxWidth * 0.38).clamp(112.0, 148.0);
        final donut = _Donut(
          slices: slices,
          total: total,
          size: size,
          currency: currency,
        );
        final legend = Column(
          children: [
            for (final s in slices)
              _LegendRow(slice: s, total: total, currency: currency),
          ],
        );
        if (stacked) {
          return Column(children: [donut, const SizedBox(height: 12), legend]);
        }
        return Row(
          children: [
            donut,
            const SizedBox(width: _gap),
            Expanded(child: legend),
          ],
        );
      },
    );
  }
}

class _Donut extends StatelessWidget {
  final List<BreakdownSlice> slices;
  final int total;
  final double size;
  final Currency currency;

  const _Donut({
    required this.slices,
    required this.total,
    required this.size,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final amount = formatRupees(total, currency: currency);
    final stroke = (size * 0.15).roundToDouble();
    return Semantics(
      container: true,
      label: 'Total spent, $amount',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        // A new set of slices sweeps in again; the same set stays put.
        key: ValueKey(
          Object.hashAll([for (final s in slices) (s.label, s.paise)]),
        ),
        tween: Tween(begin: 0, end: 1),
        duration: Motion.of(context, Motion.sweep),
        curve: Motion.sweepCurve,
        builder: (context, t, center) => CategoryDonut(
          size: size,
          strokeWidth: stroke,
          progress: t,
          trackColor: colors.card2,
          slices: [
            for (final s in slices)
              DonutSlice(value: s.paise.toDouble(), color: s.color),
          ],
          center: center!,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: stroke + 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Total',
                  style: AppType.caption.copyWith(color: colors.ink3),
                ),
                Text(
                  amount,
                  key: const ValueKey('breakdown-total'),
                  maxLines: 1,
                  style: tabularFigures(
                    AppType.section.copyWith(color: colors.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A legend row: colour dot, name over its share of the spend, amount. Not a
/// control (the arcs and rows are not tappable), so it is sized by its
/// content, not to the 48dp target.
class _LegendRow extends StatelessWidget {
  final BreakdownSlice slice;
  final int total;
  final Currency currency;

  const _LegendRow({
    required this.slice,
    required this.total,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final amount = formatRupees(slice.paise, currency: currency);
    final share = _share(slice.paise, total);
    return Semantics(
      container: true,
      label: '${slice.label}, $amount, $share of spending',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: slice.color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slice.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.secondary.copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    share,
                    style: AppType.caption.copyWith(color: colors.ink3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 88),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  amount,
                  maxLines: 1,
                  style: tabularFigures(
                    AppType.secondary.copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [paise] as a whole percent of [total]; "<1%" for a sliver.
String _share(int paise, int total) {
  if (total <= 0) return '0%';
  final percent = paise * 100 / total;
  return percent < 1 ? '<1%' : '${percent.round()}%';
}
