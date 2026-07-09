import 'package:flutter/material.dart';
import 'package:stax/data/local/app_database.dart';

import 'app_colors.dart';

/// The resolved look of a category: an accent color plus a glyph, always
/// rendered as a colored icon on a ~16% tint circle (see [tintOnCard]) -
/// never a solid disk.
@immutable
class CategoryVisual {
  final Color color;
  final IconData icon;

  const CategoryVisual({required this.color, required this.icon});
}

/// Resolves a real [Category] row to a [CategoryVisual].
///
/// The wireframe treats category color/icon as a fixed design-system
/// property (Food is always pink, Transport always orange, ...), which is a
/// UI concern - the database schema instead lets any category carry an
/// arbitrary user/seed-defined hex + icon key (see docs/DATA_MODEL.md and
/// lib/data/local/seed_data.dart), which we deliberately leave untouched.
///
/// So: the curated set of categories this app ships with, matched by name,
/// gets the exact wireframe token; anything else (a future user-created category,
/// or a seeded category outside the curated 7, e.g. "Entertainment") falls
/// back to that category's own stored `color` + `icon` fields.
CategoryVisual categoryVisual(Category category, StaxColors colors) {
  final name = category.name.toLowerCase();
  final palette = colors.categories;

  if (name.contains('food') || name.contains('dining')) {
    return CategoryVisual(color: palette.food, icon: Icons.restaurant);
  }
  if (name.contains('shop')) {
    return CategoryVisual(color: palette.shopping, icon: Icons.shopping_bag);
  }
  if (name.contains('transport')) {
    return CategoryVisual(
      color: palette.transport,
      icon: Icons.directions_car,
    );
  }
  if (name.contains('bill')) {
    return CategoryVisual(color: palette.bills, icon: Icons.receipt_long);
  }
  if (name.contains('grocer')) {
    return CategoryVisual(
      color: palette.groceries,
      icon: Icons.local_grocery_store,
    );
  }
  if (name.contains('health')) {
    return CategoryVisual(color: palette.health, icon: Icons.local_hospital);
  }
  if (name.contains('other')) {
    return CategoryVisual(color: palette.other, icon: Icons.category);
  }

  return CategoryVisual(
    color: _colorFromHex(category.color) ?? palette.other,
    icon: _iconForKey(category.icon),
  );
}

/// Same fallback lookup, for places that only have a category's raw
/// `color`/`icon` strings (e.g. a [CategorySpend] DTO) rather than a full
/// [Category] row.
CategoryVisual categoryVisualForNameAndColor(
  String name,
  String colorHex,
  StaxColors colors,
) {
  final lower = name.toLowerCase();
  final palette = colors.categories;
  if (lower.contains('food') || lower.contains('dining')) {
    return CategoryVisual(color: palette.food, icon: Icons.restaurant);
  }
  if (lower.contains('shop')) {
    return CategoryVisual(color: palette.shopping, icon: Icons.shopping_bag);
  }
  if (lower.contains('transport')) {
    return CategoryVisual(
      color: palette.transport,
      icon: Icons.directions_car,
    );
  }
  if (lower.contains('bill')) {
    return CategoryVisual(color: palette.bills, icon: Icons.receipt_long);
  }
  if (lower.contains('grocer')) {
    return CategoryVisual(
      color: palette.groceries,
      icon: Icons.local_grocery_store,
    );
  }
  if (lower.contains('health')) {
    return CategoryVisual(color: palette.health, icon: Icons.local_hospital);
  }
  return CategoryVisual(
    color: _colorFromHex(colorHex) ?? palette.other,
    icon: Icons.category,
  );
}

Color? _colorFromHex(String hex) {
  var value = hex.replaceFirst('#', '');
  if (value.length == 6) value = 'FF$value';
  final parsed = int.tryParse(value, radix: 16);
  return parsed == null ? null : Color(parsed);
}

/// Maps the icon lookup keys used by lib/data/local/seed_data.dart to
/// Material glyphs. Unknown keys (a future user-created category) fall back
/// to a generic category glyph rather than crashing.
IconData _iconForKey(String key) {
  switch (key) {
    case 'restaurant':
      return Icons.restaurant;
    case 'directions_car':
      return Icons.directions_car;
    case 'shopping_bag':
      return Icons.shopping_bag;
    case 'local_grocery_store':
      return Icons.local_grocery_store;
    case 'receipt_long':
      return Icons.receipt_long;
    case 'local_hospital':
      return Icons.local_hospital;
    case 'movie':
      return Icons.movie;
    default:
      return Icons.category;
  }
}
