import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../theme/app_theme.dart';
import '../theme/category_visuals.dart';
import '../theme/motion.dart';
import '../theme/type.dart';
import '../utils/currency.dart';
import '../utils/formatters.dart';

@immutable
class DonutSlice {
  final double value;
  final Color color;

  const DonutSlice({required this.value, required this.color});
}

/// The "where it went" category breakdown ring: one arc per category,
/// proportional to spend share, with a small gap between segments and
/// arbitrary center content (total).
class CategoryDonut extends StatelessWidget {
  final List<DonutSlice> slices;
  final Color trackColor;
  final Widget center;
  final double size;
  final double strokeWidth;

  /// 0..1 of the full turn drawn so far (entrance sweep).
  final double progress;

  const CategoryDonut({
    super.key,
    required this.slices,
    required this.trackColor,
    required this.center,
    this.size = 114,
    this.strokeWidth = 22,
    this.progress = 1,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _DonutPainter(
              slices: slices,
              trackColor: trackColor,
              strokeWidth: strokeWidth,
              progress: progress,
            ),
          ),
          center,
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<DonutSlice> slices;
  final Color trackColor;
  final double strokeWidth;
  final double progress;

  const _DonutPainter({
    required this.slices,
    required this.trackColor,
    required this.strokeWidth,
    required this.progress,
  });

  static const _gap = 2.0; // px of surface between slices, at mid-stroke

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    final total = slices.fold<double>(0, (sum, s) => sum + s.value);
    if (total <= 0) return;

    // Butt caps so a 2px gap stays 2px; the turn reveals clockwise.
    final gap = slices.length > 1 ? _gap / radius : 0.0;
    final end = -math.pi / 2 + 2 * math.pi * progress.clamp(0.0, 1.0);
    var startAngle = -math.pi / 2;
    for (final slice in slices) {
      final sweep = (slice.value / total) * (2 * math.pi);
      if (sweep <= 0) continue;
      final drawSweep = math.min(
        math.max(sweep - gap, sweep * 0.5),
        end - startAngle,
      );
      if (drawSweep <= 0) break;
      canvas.drawArc(
        rect,
        startAngle,
        drawSweep,
        false,
        Paint()
          ..color = slice.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      !identical(oldDelegate.slices, slices) ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.progress != progress;
}

/// Caps [spend] (largest first) to [cap] slices: the top `cap - 1` plus one
/// folded "Other" (merged into an existing "Other" row if there is one).
List<CategorySpend> capCategoriesWithOther(
  List<CategorySpend> spend, {
  int cap = 7,
}) {
  if (spend.length <= cap) return spend;

  final kept = spend.sublist(0, cap - 1);
  final foldedTotal = spend
      .sublist(cap - 1)
      .fold<int>(0, (sum, s) => sum + s.totalPaise);
  final otherIndex = kept.indexWhere(
    (s) => s.categoryName.toLowerCase() == 'other',
  );
  if (otherIndex != -1) {
    final existing = kept[otherIndex];
    kept[otherIndex] = CategorySpend(
      categoryId: existing.categoryId,
      categoryName: existing.categoryName,
      categoryColor: existing.categoryColor,
      totalPaise: existing.totalPaise + foldedTotal,
    );
  } else {
    kept.add(
      CategorySpend(
        categoryId: -1,
        categoryName: 'Other',
        categoryColor: '#78909C',
        totalPaise: foldedTotal,
      ),
    );
  }
  return kept..sort((a, b) => b.totalPaise.compareTo(a.totalPaise));
}

/// The Insights donut card: palette slices with 2px gaps that sweep in
/// once (800ms, emphasized decelerate), the month total in the middle.
class CategoryDonutCard extends StatelessWidget {
  final List<CategorySpend> spend;
  final Currency currency;

  const CategoryDonutCard({
    super.key,
    required this.spend,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final slices = capCategoriesWithOther(spend);
    final total = slices.fold<int>(0, (sum, s) => sum + s.totalPaise);
    // Neutral slices (Other, Entertainment) share one gray, so they merge
    // into a single last arc instead of two same-gray slices reading as one.
    final neutral = colors.categories.other;
    final arcs = <DonutSlice>[];
    var neutralPaise = 0;
    for (final s in slices) {
      final color = categoryVisualForNameAndColor(
        s.categoryName,
        s.categoryColor,
        colors,
      ).color;
      if (color == neutral) {
        neutralPaise += s.totalPaise;
      } else {
        arcs.add(DonutSlice(value: s.totalPaise.toDouble(), color: color));
      }
    }
    if (neutralPaise > 0) {
      arcs.add(DonutSlice(value: neutralPaise.toDouble(), color: neutral));
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Center(
        child: Semantics(
          container: true,
          label:
              'Spending by category, ${formatRupees(total, currency: currency)} total',
          excludeSemantics: true,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.of(context, Motion.sweep),
            curve: Motion.sweepCurve,
            builder: (context, t, center) => CategoryDonut(
              size: 168,
              strokeWidth: 24,
              progress: t,
              trackColor: colors.card2,
              slices: arcs,
              center: center!,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Total',
                      style: AppType.caption.copyWith(color: colors.ink3),
                    ),
                    // The full amount, as in the header above it; the
                    // FittedBox shrinks it to fit the ring instead.
                    Text(
                      formatRupees(total, currency: currency),
                      key: const ValueKey('donut-total'),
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
        ),
      ),
    );
  }
}
