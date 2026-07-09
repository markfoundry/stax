import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A colored glyph on a ~16% tint circle - the app's one recurring category
/// motif (recent-activity row, transaction list, category grid, ...).
/// Never a solid disk.
class CategoryIconBubble extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const CategoryIconBubble({
    super.key,
    required this.icon,
    required this.color,
    this.size = 38,
  });

  @override
  Widget build(BuildContext context) {
    final card = context.colors.card;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tintOnCard(color, card),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}
