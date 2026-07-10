import 'package:flutter/material.dart';

/// A bare line-plus-dot sparkline, rendered off-screen to a PNG by
/// [HomeWidgetService] (via home_widget's `renderFlutterWidget`) for the
/// "Spend trend" widget - RemoteViews has no live chart view, so this bitmap
/// is the only way that widget can show one.
///
/// Deliberately self-contained: `renderFlutterWidget`'s render tree only
/// wraps its child in a bare `Directionality` (see the package's own
/// source), with no `Theme`/`MediaQuery`/`Directionality`-dependent styling
/// available, so every color and size here is passed in explicitly rather
/// than looked up.
class HomeWidgetSparkline extends StatelessWidget {
  /// One value per day, oldest first. Values are relative to each other
  /// only (this never shows an axis or a currency symbol) so callers can
  /// pass paise, rupees, or any other unit consistently.
  final List<int> values;
  final Color lineColor;
  final Size size;
  final double strokeWidth;
  final double dotRadius;

  const HomeWidgetSparkline({
    super.key,
    required this.values,
    required this.lineColor,
    required this.size,
    this.strokeWidth = 6,
    this.dotRadius = 7,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size.width,
      height: size.height,
      child: CustomPaint(
        size: size,
        painter: _SparklinePainter(
          values: values,
          lineColor: lineColor,
          strokeWidth: strokeWidth,
          dotRadius: dotRadius,
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<int> values;
  final Color lineColor;
  final double strokeWidth;
  final double dotRadius;

  const _SparklinePainter({
    required this.values,
    required this.lineColor,
    required this.strokeWidth,
    required this.dotRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final dotPaint = Paint()..color = lineColor;

    if (values.length == 1) {
      canvas.drawCircle(
        Offset(size.width - dotRadius, size.height / 2),
        dotRadius,
        dotPaint,
      );
      return;
    }

    // Values are spend, never negative, and 0 is a meaningful floor (a
    // no-spend day) rather than something to zoom in past - so the chart
    // always starts its scale at 0, not at the window's minimum.
    final highest = values.reduce((a, b) => a > b ? a : b);
    final range = highest == 0 ? 1 : highest;

    // Keeps the line and its end dot from clipping against the canvas
    // edges, top/bottom and on the final point's right edge.
    final verticalPad = dotRadius + strokeWidth / 2;
    final usableHeight = size.height - verticalPad * 2;
    final usableWidth = size.width - dotRadius;

    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          usableWidth * i / (values.length - 1),
          verticalPad + usableHeight * (1 - values[i] / range),
        ),
    ];

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(points.last, dotRadius, dotPaint);
  }

  // Only ever painted once per render (a fresh off-screen tree per call,
  // see renderFlutterWidget), so repainting isn't a real cost to weigh -
  // comparing fields is just to satisfy CustomPainter's contract.
  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.dotRadius != dotRadius;
}
