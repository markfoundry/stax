import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The indigo "spent vs budget" hero ring: a track circle, a rounded-cap
/// progress arc starting at 12 o'clock, a small brand-colored "start dot"
/// marking that origin, an optional pace tick, and arbitrary center content.
class BudgetRing extends StatelessWidget {
  final double progress; // 0..1, caller clamps

  /// Fraction of the month elapsed; draws a static tick there when set.
  final double? pace;
  final Color? paceColor;

  /// Replaces the center content for screen readers.
  final String? semanticLabel;
  final Color trackColor;
  final Color progressColor;
  final Color dotColor;
  final Color haloColor;
  final Widget center;
  final double size;
  final double strokeWidth;

  const BudgetRing({
    super.key,
    required this.progress,
    this.pace,
    this.paceColor,
    this.semanticLabel,
    required this.trackColor,
    required this.progressColor,
    required this.dotColor,
    required this.haloColor,
    required this.center,
    this.size = 186,
    this.strokeWidth = 13,
  });

  @override
  Widget build(BuildContext context) {
    final ring = SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _RingPainter(
              progress: progress,
              trackColor: trackColor,
              progressColor: progressColor,
              strokeWidth: strokeWidth,
              pace: pace,
              paceColor: paceColor ?? progressColor,
              haloColor: haloColor,
            ),
          ),
          Positioned(
            top: strokeWidth / 2 - 5.5,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
                border: Border.all(color: haloColor, width: 3),
              ),
            ),
          ),
          center,
        ],
      ),
    );
    if (semanticLabel == null) return ring;
    return Semantics(
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: ring,
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;
  final double? pace;
  final Color paceColor;
  final Color haloColor;

  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
    required this.pace,
    required this.paceColor,
    required this.haloColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false, trackPaint);

    final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    if (sweep > 0) {
      final progressPaint = Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      // Starts at 12 o'clock (-90deg) and sweeps clockwise.
      canvas.drawArc(rect, -math.pi / 2, sweep, false, progressPaint);
    }

    final pace = this.pace;
    if (pace == null) return;
    // A radial tick across the track at "where an even pace would be",
    // cut out of the ring by a halo so it reads on track and arc alike.
    final angle = -math.pi / 2 + 2 * math.pi * pace.clamp(0.0, 1.0);
    final dir = Offset(math.cos(angle), math.sin(angle));
    final reach = strokeWidth / 2 + 4;
    final a = center + dir * (radius - reach);
    final b = center + dir * (radius + reach);
    canvas
      ..drawLine(
        a,
        b,
        Paint()
          ..color = haloColor
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        a,
        b,
        Paint()
          ..color = paceColor
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.pace != pace ||
      oldDelegate.paceColor != paceColor ||
      oldDelegate.haloColor != haloColor;
}
