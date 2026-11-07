import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../theme/app_theme.dart';
import '../theme/category_visuals.dart';
import '../theme/motion.dart';
import '../theme/type.dart';
import '../utils/currency.dart';
import '../utils/formatters.dart';
import 'category_icon_bubble.dart';

/// One coin in the Stack: a category's spend with its palette color.
@immutable
class StackSlab {
  final String label;
  final int paise;
  final Color color;
  final IconData icon;

  const StackSlab({
    required this.label,
    required this.paise,
    required this.color,
    required this.icon,
  });
}

const kEverythingElse = 'Everything else';

/// Bottom-up slabs: the top [keep] hued categories by spend in the fixed
/// palette order (Shopping, Food, Health, Bills, Transport, Groceries, then
/// the rest by spend), plus one neutral "Everything else" on top. Neutral
/// categories (Other, Entertainment) fold into it so only one gray slab
/// shows. Colors come only from the category palette, never a state role.
List<StackSlab> stackSlabs(
  List<CategorySpend> spend,
  StaxColors colors, {
  int keep = 6,
}) {
  final neutral = colors.categories.other;
  final hued = <(CategorySpend, CategoryVisual)>[];
  var rest = 0;
  for (final s in spend) {
    if (s.totalPaise <= 0) continue;
    final v = categoryVisualForNameAndColor(
      s.categoryName,
      s.categoryColor,
      colors,
    );
    if (v.color == neutral) {
      rest += s.totalPaise;
    } else {
      hued.add((s, v));
    }
  }
  hued.sort((a, b) => b.$1.totalPaise.compareTo(a.$1.totalPaise));
  rest += hued.skip(keep).fold<int>(0, (sum, e) => sum + e.$1.totalPaise);
  final kept = hued.take(keep).toList()
    ..sort((a, b) {
      final byOrder = _order(
        a.$1.categoryName,
      ).compareTo(_order(b.$1.categoryName));
      return byOrder != 0
          ? byOrder
          : b.$1.totalPaise.compareTo(a.$1.totalPaise);
    });

  return [
    for (final (s, v) in kept)
      StackSlab(
        label: s.categoryName,
        paise: s.totalPaise,
        color: v.color,
        icon: v.icon,
      ),
    if (rest > 0)
      StackSlab(
        label: kEverythingElse,
        paise: rest,
        // The one neutral slab; ink3 passes 4.5:1 on the card2 track.
        color: colors.ink3,
        icon: Icons.more_horiz_rounded,
      ),
  ];
}

int _order(String name) {
  final n = name.toLowerCase();
  const keys = [
    ['shop'],
    ['food', 'dining'],
    ['health'],
    ['bill'],
    ['transport'],
    ['grocer'],
  ];
  for (var i = 0; i < keys.length; i++) {
    if (keys[i].any(n.contains)) return i;
  }
  return keys.length;
}

/// The Home "Stack": one column of rounded slabs, height = spend, with a
/// dashed budget ceiling once spend nears the budget, next to a 48dp legend
/// row per slab (top row = top slab). Slabs grow bottom-up on first build
/// and tween to new heights when the data changes.
class CategoryStack extends StatefulWidget {
  /// Bottom-up, as returned by [stackSlabs].
  final List<StackSlab> slabs;
  final int? budget;
  final Currency currency;

  const CategoryStack({
    super.key,
    required this.slabs,
    required this.currency,
    this.budget,
  });

  static const rowHeight = 48.0;
  static const _columnWidth = 56.0;
  static const _stagger = Duration(milliseconds: 40);
  static const _grow = Duration(milliseconds: 600);

  @override
  State<CategoryStack> createState() => _CategoryStackState();
}

class _CategoryStackState extends State<CategoryStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  bool _entrance = true;
  Map<String, double> _from = const {};
  double _fromMax = 0;

  /// The column fills with spend; once spend reaches 80% of the budget the
  /// ceiling joins the scale, so the headroom up to the line shows.
  static double _scale(CategoryStack w) {
    final total = w.slabs.fold<int>(0, (sum, s) => sum + s.paise);
    final budget = w.budget ?? 0;
    final near = budget > 0 && total >= budget * 0.8;
    return (near ? math.max(total, budget) : total).toDouble();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_entrance || _c.isAnimating || _c.value == 1) return;
    final n = widget.slabs.length;
    _c.duration =
        CategoryStack._grow + CategoryStack._stagger * math.max(0, n - 1);
    if (Motion.reduce(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(CategoryStack old) {
    super.didUpdateWidget(old);
    List<(String, int)> key(CategoryStack w) => [
      for (final s in w.slabs) (s.label, s.paise),
    ];
    if (old.budget == widget.budget && listEquals(key(old), key(widget))) {
      return;
    }
    // Hold every slab where it is now and tween only what moved.
    final shown = _shown(old.slabs, _scale(old));
    _from = {
      for (var i = 0; i < old.slabs.length; i++)
        old.slabs[i].label: shown.$1[i],
    };
    _fromMax = shown.$2;
    _entrance = false;
    _c.duration = Motion.of(
      context,
      Motion.roll + const Duration(milliseconds: 80),
    );
    _c.forward(from: 0);
  }

  /// Displayed (values, scale max) at the controller's current value.
  (List<double>, double) _shown(List<StackSlab> slabs, double targetMax) {
    final t = _c.value;
    if (_entrance) {
      final total = _c.duration?.inMilliseconds ?? 1;
      return (
        [
          for (var i = 0; i < slabs.length; i++)
            slabs[i].paise *
                Interval(
                  math.min(
                    1,
                    i * CategoryStack._stagger.inMilliseconds / total,
                  ),
                  math.min(
                    1,
                    (i * CategoryStack._stagger.inMilliseconds +
                            CategoryStack._grow.inMilliseconds) /
                        total,
                  ),
                  curve: Easing.standardDecelerate,
                ).transform(t),
        ],
        targetMax,
      );
    }
    final k = const Interval(80 / 530, 1, curve: Motion.rollCurve).transform(t);
    double lerp(double a, double b) => a + (b - a) * k;
    return (
      [for (final s in slabs) lerp(_from[s.label] ?? 0, s.paise.toDouble())],
      lerp(_fromMax == 0 ? targetMax : _fromMax, targetMax),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final slabs = widget.slabs;
    final height = CategoryStack.rowHeight * math.max(slabs.length, 3);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final (values, max) = _shown(slabs, _scale(widget));
                return CustomPaint(
                  size: Size(CategoryStack._columnWidth, height),
                  painter: _StackPainter(
                    values: values,
                    colors: [for (final s in slabs) s.color],
                    max: max,
                    budget: widget.budget?.toDouble(),
                    track: colors.card2,
                    ceiling: colors.ink2,
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            children: [
              for (final s in slabs.reversed)
                CategoryLegendRow(
                  icon: s.icon,
                  color: s.color,
                  label: s.label,
                  amount: formatRupees(s.paise, currency: widget.currency),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A 48dp legend row: icon bubble, name, amount; read as "Food, Rs 1,200".
class CategoryLegendRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String amount;

  const CategoryLegendRow({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      label: '$label, $amount',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: CategoryStack.rowHeight),
        child: Row(
          children: [
            CategoryIconBubble(icon: icon, color: color, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.secondary.copyWith(
                  color: colors.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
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

class _StackPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final double max;
  final double? budget;
  final Color track;
  final Color ceiling;

  const _StackPainter({
    required this.values,
    required this.colors,
    required this.max,
    required this.budget,
    required this.track,
    required this.ceiling,
  });

  static const _gap = 2.0;
  static const _radius = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(_radius),
      ),
      Paint()..color = track,
    );
    if (max <= 0) return;

    final usable = h - _gap * math.max(0, values.length - 1);
    var y = h;
    for (var i = 0; i < values.length; i++) {
      final slab = values[i] / max * usable;
      if (slab <= 0.5) continue;
      final r = math.min(_radius, slab / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0, y - slab, w, y),
          Radius.circular(r),
        ),
        Paint()..color = colors[i],
      );
      y -= slab + _gap;
    }

    final b = budget;
    if (b == null || b <= 0 || b > max) return;
    final cy = (h - b / max * h).clamp(1.0, h - 1);
    final dash = Paint()
      ..color = ceiling
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var x = -4.0; x < w + 4; x += 7) {
      canvas.drawLine(Offset(x, cy), Offset(math.min(x + 4, w + 4), cy), dash);
    }
  }

  @override
  bool shouldRepaint(covariant _StackPainter old) =>
      old.max != max ||
      old.budget != budget ||
      old.track != track ||
      old.ceiling != ceiling ||
      !listEquals(old.values, values) ||
      !listEquals(old.colors, colors);
}
