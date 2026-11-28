import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/category_visuals.dart';

/// Swatch grid for a color palette - "the app palette" the category and
/// goal create/edit forms both offer (see CategoriesScreen, GoalFormSheet).
/// The selected swatch gets a ring border plus a checkmark in whichever of
/// black/white reads better on it. A [selected] color that isn't in
/// [swatches] (a palette hex was retuned after it was saved) rings the
/// nearest swatch instead of showing no selection at all.
class ColorSwatchPicker extends StatelessWidget {
  final List<Color> swatches;
  final Color selected;
  final ValueChanged<Color> onSelected;

  const ColorSwatchPicker({
    super.key,
    required this.swatches,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = nearestSwatch(swatches, selected);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final swatch in swatches)
          GestureDetector(
            onTap: () => onSelected(swatch),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: swatch,
                shape: BoxShape.circle,
                border: swatch == active
                    ? Border.all(color: colors.ink, width: 2.5)
                    : null,
              ),
              child: swatch == active
                  ? Icon(
                      Icons.check,
                      size: 18,
                      color: swatch.computeLuminance() > 0.5
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

/// The swatch matching [color] exactly, else the closest one by RGB
/// distance; null only for an empty palette.
Color? nearestSwatch(List<Color> swatches, Color color) {
  Color? best;
  var bestDistance = double.infinity;
  for (final swatch in swatches) {
    if (swatch.toARGB32() == color.toARGB32()) return swatch;
    final dr = swatch.r - color.r;
    final dg = swatch.g - color.g;
    final db = swatch.b - color.b;
    final distance = dr * dr + dg * dg + db * db;
    if (distance < bestDistance) {
      bestDistance = distance;
      best = swatch;
    }
  }
  return best;
}

/// Icon grid for [curatedCategoryIcons] - shared by the category and goal
/// create/edit forms. The selected icon is shown tinted in the currently
/// picked color, on a matching tinted circle - the same "colored glyph on a
/// tint circle" motif [CategoryIconBubble] uses elsewhere, so the picker
/// previews exactly what the category/goal will look like once saved.
class CuratedIconPicker extends StatelessWidget {
  final String selectedKey;
  final Color swatchColor;
  final ValueChanged<String> onSelected;

  const CuratedIconPicker({
    super.key,
    required this.selectedKey,
    required this.swatchColor,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final entry in curatedCategoryIcons.entries)
          GestureDetector(
            onTap: () => onSelected(entry.key),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: entry.key == selectedKey
                    ? tintOnCard(swatchColor, colors.card)
                    : colors.card2,
                shape: BoxShape.circle,
                border: entry.key == selectedKey
                    ? Border.all(color: swatchColor, width: 1.5)
                    : null,
              ),
              child: Icon(
                entry.value,
                size: 19,
                color: entry.key == selectedKey ? swatchColor : colors.ink2,
              ),
            ),
          ),
      ],
    );
  }
}
