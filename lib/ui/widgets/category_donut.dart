import 'dart:math' as math;

import 'package:flutter/material.dart';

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

  const CategoryDonut({
    super.key,
    required this.slices,
    required this.trackColor,
    required this.center,
    this.size = 114,
    this.strokeWidth = 22,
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

  const _DonutPainter({
    required this.slices,
    required this.trackColor,
    required this.strokeWidth,
  });

  static const _gapRadians = 0.035; // ~2deg breathing room between slices

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final total = slices.fold<double>(0, (sum, s) => sum + s.value);
    if (total <= 0) {
      final emptyPaint = Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawArc(rect, 0, 2 * math.pi, false, emptyPaint);
      return;
    }

    var startAngle = -math.pi / 2;
    for (final slice in slices) {
      final sweep = (slice.value / total) * (2 * math.pi);
      if (sweep <= 0) continue;
      final drawSweep = math.max(sweep - _gapRadians, sweep * 0.5);
      final paint = Paint()
        ..color = slice.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, drawSweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      !identical(oldDelegate.slices, slices) ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth;
}
