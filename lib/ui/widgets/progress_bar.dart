import 'package:flutter/material.dart';

/// A flat, pill-shaped progress track + fill - the horizontal bar shared by
/// Analytics' category breakdown and Budgets' per-category rows. Always a
/// track (behind) plus a proportionally-sized fill (in front), matching the
/// wireframe's `.bar > i` pattern.
class ProgressBar extends StatelessWidget {
  final double fraction; // 0..1, caller clamps
  final Color color;
  final Color trackColor;
  final double height;

  const ProgressBar({
    super.key,
    required this.fraction,
    required this.color,
    required this.trackColor,
    this.height = 9,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: trackColor)),
            FractionallySizedBox(
              widthFactor: fraction.clamp(0.0, 1.0),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
