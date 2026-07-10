// Regression coverage for the Entertainment/Other color collision fix and
// the resulting 8-color palette audit (see app_colors.dart's CategoryPalette
// and category_visuals.dart). Pure Dart-level checks - no widget pumping
// needed, since categoryVisual/categoryVisualForNameAndColor are plain
// functions over a StaxColors instance.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_colors.dart';
import 'package:stax/ui/theme/category_visuals.dart';

void main() {
  for (final entry in {'dark': StaxColors.dark, 'light': StaxColors.light}.entries) {
    final themeName = entry.key;
    final colors = entry.value;

    test('$themeName: Entertainment no longer collides with Other', () {
      final entertainment = categoryVisualForNameAndColor('Entertainment', '#FFCA28', colors);
      final other = categoryVisualForNameAndColor('Other', '#78909C', colors);

      expect(entertainment.color, isNot(equals(other.color)));
      expect(entertainment.color, colors.categories.entertainment);
    });

    test('$themeName: categoryVisual resolves Entertainment to its own palette entry', () {
      // Mirrors how seed_data.dart actually seeds it - name matters, not
      // the raw stored hex (still the old #FFCA28 seed value).
      final visual = categoryVisualForNameAndColor('Entertainment', '#FFCA28', colors);
      expect(visual.icon, Icons.movie);
      expect(visual.color, colors.categories.entertainment);
    });

    test('$themeName: the 8 category swatches are all distinct', () {
      final swatches = colors.categories.swatches;
      final distinctArgb = swatches.map((c) => c.toARGB32()).toSet();

      expect(swatches, hasLength(8));
      // Fails if any two categories share an exact color, same bug class as
      // the Entertainment/Other collision this fix addresses.
      expect(distinctArgb, hasLength(8));
    });

    test('$themeName: Entertainment is clearly different from Food and from the indigo data color', () {
      final entertainment = colors.categories.entertainment;
      final food = colors.categories.food;
      final data = colors.data;

      expect(entertainment, isNot(equals(food)));
      expect(entertainment, isNot(equals(data)));
    });
  }

  test('colorToHex round-trips through categoryVisualForNameAndColor for a custom category', () {
    const custom = Color(0xFF123456);
    // A name that doesn't match any curated keyword, so resolution falls
    // through to parsing the raw hex - colorToHex's actual usage pattern.
    final visual = categoryVisualForNameAndColor(
      'Custom Bucket',
      colorToHex(custom),
      StaxColors.dark,
    );

    expect(visual.color, custom);
  });

  test('colorToHex formats as an uppercase #RRGGBB string', () {
    expect(colorToHex(const Color(0xFF1FB488)), '#1FB488');
    expect(colorToHex(const Color(0xFFB83ADF)), '#B83ADF');
  });
}
