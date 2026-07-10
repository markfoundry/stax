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
/// So: every category this app seeds by default (lib/data/local/seed_data.dart)
/// is matched by name to a curated wireframe token. "Entertainment" gets its
/// own [CategoryPalette.entertainment] accent (added post-v3, once sharing
/// "other"'s coral turned out to make the two indistinguishable); "Income"
/// still folds onto the app's existing green "money in" convention
/// ([StaxColors.good]) rather than getting its own category-palette slot.
/// Only a category outside this curated set - i.e. one a user creates
/// through the category form - falls back to its own stored `color` +
/// `icon` fields.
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
  if (name.contains('entertain') || name.contains('movie')) {
    // Its own accent - previously grouped under the "other" accent, which
    // made the two indistinguishable in every dot/bar/legend - rather than
    // falling back to its raw seed hex (#FFCA28).
    return CategoryVisual(color: palette.entertainment, icon: Icons.movie);
  }
  if (name.contains('income') || name.contains('salary')) {
    // Income shares the app's existing green "money in" convention (see
    // the isIncome branches in the transaction/recent-activity rows)
    // rather than getting its own CategoryPalette slot.
    return CategoryVisual(color: colors.good, icon: Icons.payments_rounded);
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
  if (lower.contains('entertain') || lower.contains('movie')) {
    return CategoryVisual(color: palette.entertainment, icon: Icons.movie);
  }
  if (lower.contains('income') || lower.contains('salary')) {
    return CategoryVisual(color: colors.good, icon: Icons.payments_rounded);
  }
  if (lower.contains('other')) {
    return CategoryVisual(color: palette.other, icon: Icons.category);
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

/// Inverse of [_colorFromHex]: renders a picked [Color] back to the
/// `#RRGGBB` string `Category.color` stores (the category create/edit form's
/// color picker only ever offers exact [CategoryPalette.swatches] values, so
/// this round-trips losslessly). Built on [Color.toARGB32] rather than the
/// deprecated `.value`/`.red`/`.green`/`.blue` getters.
String colorToHex(Color color) {
  final argb = color.toARGB32() & 0xFFFFFF;
  return '#${argb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// Lookup keys used by lib/data/local/seed_data.dart's defaults, plus every
/// extra glyph the category create/edit icon picker offers (see
/// CategoriesScreen) - one shared table so the picker and [_iconForKey] can
/// never drift out of sync. Map order is the picker's display order.
const Map<String, IconData> curatedCategoryIcons = {
  'restaurant': Icons.restaurant,
  'directions_car': Icons.directions_car,
  'shopping_bag': Icons.shopping_bag,
  'local_grocery_store': Icons.local_grocery_store,
  'receipt_long': Icons.receipt_long,
  'local_hospital': Icons.local_hospital,
  'movie': Icons.movie,
  'payments': Icons.payments_rounded,
  'category': Icons.category,
  'subscriptions': Icons.subscriptions,
  'sports_esports': Icons.sports_esports,
  'flight': Icons.flight,
  'school': Icons.school,
  'pets': Icons.pets,
  'fitness_center': Icons.fitness_center,
  'coffee': Icons.coffee,
  'home': Icons.home_outlined,
  'card_giftcard': Icons.card_giftcard,
  'savings': Icons.savings,
  'celebration': Icons.celebration,
  'build': Icons.build,
  'wifi': Icons.wifi,
  'phone_iphone': Icons.phone_iphone,
  'local_bar': Icons.local_bar,
};

/// Resolves a stored `Category.icon` key to a glyph. Unknown keys (shouldn't
/// happen via the picker, which only ever writes a [curatedCategoryIcons]
/// key, but stored data can outlive the app version that wrote it) fall back
/// to a generic category glyph rather than crashing.
IconData _iconForKey(String key) => curatedCategoryIcons[key] ?? Icons.category;
