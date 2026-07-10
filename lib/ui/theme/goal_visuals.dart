import 'package:flutter/material.dart';
import 'package:stax/data/local/app_database.dart';

import 'app_colors.dart';
import 'category_visuals.dart' show curatedCategoryIcons;

/// The resolved look of a goal: an accent color plus a glyph - the same
/// "colored glyph on a tint circle" motif categories use (see
/// [CategoryVisual] in category_visuals.dart), but a goal's color/icon
/// always come straight from its own stored fields rather than folding onto
/// a curated named palette - there's no fixed set of "well known" goals the
/// way Food/Transport/... are for categories.
@immutable
class GoalVisual {
  final Color color;
  final IconData icon;

  const GoalVisual({required this.color, required this.icon});
}

/// Resolves a [SavingsGoal] row to a [GoalVisual]. Reuses the same curated
/// icon set the category form picks from (see [curatedCategoryIcons]),
/// since GoalFormSheet's icon picker offers that exact set.
GoalVisual goalVisual(SavingsGoal goal, StaxColors colors) {
  return GoalVisual(
    color: colorFromHex(goal.color) ?? colors.brand,
    icon: curatedCategoryIcons[goal.icon] ?? Icons.savings,
  );
}
