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
    // Each 38dp circle sits in a 48dp tap target; the 12dp gap between circles
    // is split into the 2dp Wrap spacing plus that padding, so they look the
    // same as before.
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        for (var i = 0; i < swatches.length; i++)
          Semantics(
            button: true,
            selected: swatches[i] == active,
            label: 'Color ${i + 1} of ${swatches.length}',
            excludeSemantics: true,
            onTap: () => onSelected(swatches[i]),
            child: GestureDetector(
              key: ValueKey('color-swatch-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(swatches[i]),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: swatches[i],
                      shape: BoxShape.circle,
                      border: swatches[i] == active
                          ? Border.all(color: colors.ink, width: 2.5)
                          : null,
                    ),
                    child: swatches[i] == active
                        ? Icon(
                            Icons.check,
                            size: 18,
                            color: swatches[i].computeLuminance() > 0.5
                                ? Colors.black
                                : Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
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
    // 42dp circles in 48dp tap targets: 10dp gap = 4dp spacing + 6dp padding.
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final entry in curatedCategoryIcons.entries)
          Semantics(
            button: true,
            selected: entry.key == selectedKey,
            label: iconLabel(entry.key),
            excludeSemantics: true,
            onTap: () => onSelected(entry.key),
            child: GestureDetector(
              key: ValueKey('icon-option-${entry.key}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(entry.key),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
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
                      color: entry.key == selectedKey
                          ? swatchColor
                          : colors.ink2,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Spoken name for a curated icon key: "local_grocery_store" -> "Local
/// grocery store".
String iconLabel(String key) {
  final words = key.replaceAll('_', ' ');
  return '${words[0].toUpperCase()}${words.substring(1)}';
}
