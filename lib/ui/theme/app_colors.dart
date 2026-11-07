import 'package:flutter/material.dart';

/// The app's curated category accent colors, keyed by name rather than by
/// the free-form hex a [Category] row stores in the database. Six hues plus
/// a neutral (ink3) shared by Entertainment and Other; category_visuals.dart
/// maps a real [Category] onto one of these by name, falling back to the
/// category's own stored color for anything outside this curated set.
@immutable
class CategoryPalette {
  final Color food;
  final Color shopping;
  final Color transport;
  final Color bills;
  final Color groceries;
  final Color health;
  final Color entertainment;
  final Color other;

  const CategoryPalette({
    required this.food,
    required this.shopping,
    required this.transport,
    required this.bills,
    required this.groceries,
    required this.health,
    required this.entertainment,
    required this.other,
  });

  /// The picker swatches (see CategoriesScreen), in the fixed category
  /// order validated with the dataviz palette check, plus the one neutral
  /// shared by Entertainment and Other. Never includes a state color.
  List<Color> get swatches => [
    shopping,
    food,
    health,
    bills,
    transport,
    groceries,
    other,
  ];
}

/// Design tokens pulled 1:1 from design/wireframes-v3.html's CSS custom
/// properties (`:root` for light, `:root[data-theme="dark"]` for dark).
/// Registered as a [ThemeExtension] so widgets read
/// `Theme.of(context).extension<StaxColors>()!` instead of hardcoding hex.
@immutable
class StaxColors extends ThemeExtension<StaxColors> {
  // Surfaces.
  final Color bg;
  final Color card;
  final Color card2;
  final Color line;
  final Color line2;

  // Text.
  final Color ink;
  final Color ink2;
  final Color ink3;

  // Brand (lime accent - CTAs, nav, active states).
  final Color brand;
  final Color brandOn;
  final Color brandSoft;

  // Data (indigo - budget ring, trend charts).
  final Color data;
  final Color dataTrack;

  /// Past-month trend bars: dimmer than [data], still 3:1 on card.
  final Color dataPast;

  // State: good = verdigris (safe, income), warn = copper (caution),
  // crit = over budget only. Soft tints are fills, never text.
  final Color good;
  final Color goodInk;
  final Color warn;
  final Color warnSoft;
  final Color crit;
  final Color critSoft;

  final CategoryPalette categories;

  const StaxColors({
    required this.bg,
    required this.card,
    required this.card2,
    required this.line,
    required this.line2,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.brand,
    required this.brandOn,
    required this.brandSoft,
    required this.data,
    required this.dataTrack,
    required this.dataPast,
    required this.good,
    required this.goodInk,
    required this.warn,
    required this.warnSoft,
    required this.crit,
    required this.critSoft,
    required this.categories,
  });

  static const dark = StaxColors(
    bg: Color(0xFF131418),
    card: Color(0xFF1C1D23),
    card2: Color(0xFF26272F),
    line: Color(0xFF2E2F37),
    line2: Color(0xFF212228),
    ink: Color(0xFFF2F2EE),
    ink2: Color(0xFFB4B9C6),
    ink3: Color(0xFF8D93A3),
    brand: Color(0xFFA3E635),
    brandOn: Color(0xFF0C1400),
    brandSoft: Color(0xFF323D26),
    data: Color(0xFF8983F2),
    dataTrack: Color(0xFF232340),
    dataPast: Color(0xFF6662B0),
    good: Color(0xFF4FD1B5),
    goodInk: Color(0xFF4FD1B5),
    warn: Color(0xFFF0895F),
    warnSoft: Color(0xFF3E2E2D),
    crit: Color(0xFFFF6B6B),
    critSoft: Color(0xFF402A2F),
    categories: CategoryPalette(
      shopping: Color(0xFF3987E5),
      food: Color(0xFFD55181),
      health: Color(0xFFC98500),
      bills: Color(0xFF1EA5B8),
      transport: Color(0xFFD95926),
      groceries: Color(0xFF199E70),
      entertainment: Color(0xFF8D93A3),
      other: Color(0xFF8D93A3),
    ),
  );

  static const light = StaxColors(
    bg: Color(0xFFF6F6F3),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFF1F1EC),
    line: Color(0xFFE6E6DF),
    line2: Color(0xFFEFEFE9),
    ink: Color(0xFF141410),
    ink2: Color(0xFF454B58),
    ink3: Color(0xFF5E6575),
    brand: Color(0xFF4D7C0F),
    brandOn: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFEAEFE2),
    data: Color(0xFF4A3AA7),
    dataTrack: Color(0xFFE7E5F7),
    dataPast: Color(0xFF9289CA),
    good: Color(0xFF0A6F62),
    goodInk: Color(0xFF0A6F62),
    warn: Color(0xFFB23F17),
    warnSoft: Color(0xFFF6E8E3),
    crit: Color(0xFFC42B2B),
    critSoft: Color(0xFFF8E6E6),
    categories: CategoryPalette(
      shopping: Color(0xFF2A78D6),
      food: Color(0xFFE87BA4),
      health: Color(0xFFEDA100),
      bills: Color(0xFF1A8FB0),
      transport: Color(0xFFEB6834),
      groceries: Color(0xFF1BAF7A),
      entertainment: Color(0xFF5E6575),
      other: Color(0xFF5E6575),
    ),
  );

  @override
  StaxColors copyWith() => this;

  @override
  StaxColors lerp(ThemeExtension<StaxColors>? other, double t) {
    // Tokens swap discretely at the theme boundary rather than animate
    // between palettes - identical to how the wireframe's toggle behaves.
    if (other is! StaxColors) return this;
    return t < 0.5 ? this : other;
  }
}

/// Mirrors CSS's `color-mix(in srgb, X 16%, card)`, used everywhere a
/// category icon needs a "tinted circle" background instead of a solid
/// disk. Computed at the call site (not baked into [StaxColors]) so it
/// stays correct for both themes and for arbitrary category colors that
/// aren't part of the curated [CategoryPalette].
Color tintOnCard(Color foreground, Color card) =>
    Color.lerp(card, foreground, 0.16)!;

/// Parses a stored `#RRGGBB` hex string (a [Category] or [SavingsGoal]'s
/// `color` column) back to a [Color] - null if [hex] isn't valid. Shared by
/// both domains since neither's color picker offers anything an app-neutral
/// hex codec can't round-trip.
Color? colorFromHex(String hex) {
  var value = hex.replaceFirst('#', '');
  if (value.length == 6) value = 'FF$value';
  final parsed = int.tryParse(value, radix: 16);
  return parsed == null ? null : Color(parsed);
}

/// Inverse of [colorFromHex]: renders a picked [Color] back to the
/// `#RRGGBB` string form the database stores (the category/goal create-edit
/// forms' color pickers only ever offer exact swatch values, so this
/// round-trips losslessly). Built on [Color.toARGB32] rather than the
/// deprecated `.value`/`.red`/`.green`/`.blue` getters.
String colorToHex(Color color) {
  final argb = color.toARGB32() & 0xFFFFFF;
  return '#${argb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
