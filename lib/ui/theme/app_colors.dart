import 'package:flutter/material.dart';

/// The app's curated category accent colors, keyed by name rather than by
/// the free-form hex a [Category] row stores in the database. These are the
/// pixel-exact tokens from design/wireframes-v3.html; category_visuals.dart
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

  /// Every curated category color, in the app's canonical category order.
  /// This *is* "the app palette" the category create/edit color picker
  /// offers (see CategoriesScreen) - keeping it a getter here (rather than a
  /// literal list built at the call site) means the picker can never drift
  /// out of sync with this class's fields.
  List<Color> get swatches => [
    food,
    shopping,
    transport,
    bills,
    groceries,
    health,
    entertainment,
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

  // Status.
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
    ink2: Color(0xFFB0B0B8),
    ink3: Color(0xFF7F7F88),
    brand: Color(0xFFA3E635),
    brandOn: Color(0xFF0C1400),
    brandSoft: Color(0xFF1D2A08),
    data: Color(0xFF8983F2),
    dataTrack: Color(0xFF232340),
    good: Color(0xFF3AD13A),
    goodInk: Color(0xFF4FD94F),
    warn: Color(0xFFFAB219),
    warnSoft: Color(0xFF332A0E),
    crit: Color(0xFFE66767),
    critSoft: Color(0xFF3A1F1F),
    categories: CategoryPalette(
      food: Color(0xFFEC6BA0),
      shopping: Color(0xFF3987E5),
      transport: Color(0xFFE0632F),
      bills: Color(0xFF28AB28),
      groceries: Color(0xFF1FB488),
      health: Color(0xFFD59A1E),
      // Purple, hue ~286°: roughly equidistant from food's pink (335°) and
      // from the indigo `data` accent (#8983F2, 243°) - see the audit note
      // on the light palette below for the full 8-color hue map.
      entertainment: Color(0xFFB83ADF),
      other: Color(0xFFE66767),
    ),
  );

  static const light = StaxColors(
    bg: Color(0xFFF6F6F3),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFF1F1EC),
    line: Color(0xFFE6E6DF),
    line2: Color(0xFFEFEFE9),
    ink: Color(0xFF141410),
    ink2: Color(0xFF5C5B56),
    ink3: Color(0xFF8B8A83),
    brand: Color(0xFF4D7C0F),
    brandOn: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFEAF3D8),
    data: Color(0xFF4A3AA7),
    dataTrack: Color(0xFFE7E5F7),
    good: Color(0xFF0CA30C),
    goodInk: Color(0xFF0A7F0A),
    warn: Color(0xFFC98500),
    warnSoft: Color(0xFFFBECCD),
    crit: Color(0xFFD03B3B),
    critSoft: Color(0xFFF8DEDE),
    categories: CategoryPalette(
      food: Color(0xFFD6558A),
      shopping: Color(0xFF2A78D6),
      transport: Color(0xFFEB6834),
      bills: Color(0xFF1A8A1A),
      groceries: Color(0xFF1BAF7A),
      health: Color(0xFFC98500),
      // Same purple hue as dark's `entertainment` (~286°), darkened/desaturated
      // to match how every other category color shifts between themes.
      //
      // Full 8-color hue audit (dark theme; light shares the same hues):
      // other 0°, transport 18°, health 41°, bills 120°, groceries 162°,
      // shopping 213°, entertainment 286° (new), food 335°. Closest pair is
      // now entertainment<->food at 49° apart (was 0° - an exact duplicate
      // of "other") and entertainment<->data(243°) at 43° apart. transport/
      // health/other sit closer together (18-23°) but are pre-existing,
      // pixel-exact wireframe tokens in a deliberately warm orange/gold/red
      // family, distinguished by saturation+lightness, not a duplicate like
      // entertainment/other was - left as-is.
      entertainment: Color(0xFFA72ECC),
      other: Color(0xFFE34948),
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
