// Palette rules from the redesign (see app_colors.dart's CategoryPalette and
// category_visuals.dart): six fixed hues, one shared neutral, no state color.
// Pure Dart-level checks over a StaxColors instance.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_colors.dart';
import 'package:stax/ui/theme/category_visuals.dart';

void main() {
  for (final entry in {
    'dark': StaxColors.dark,
    'light': StaxColors.light,
  }.entries) {
    final themeName = entry.key;
    final colors = entry.value;

    test('$themeName: Entertainment and Other share the neutral ink3', () {
      final entertainment = categoryVisualForNameAndColor(
        'Entertainment',
        '#FFCA28',
        colors,
      );
      final other = categoryVisualForNameAndColor('Other', '#78909C', colors);

      expect(entertainment.icon, Icons.movie);
      expect(entertainment.color, colors.ink3);
      expect(other.color, colors.ink3);
    });

    test(
      '$themeName: the 7 picker swatches are distinct and exclude state colors',
      () {
        final swatches = colors.categories.swatches;
        final distinctArgb = swatches.map((c) => c.toARGB32()).toSet();

        expect(swatches, hasLength(7));
        expect(distinctArgb, hasLength(7));
        for (final state in [
          colors.crit,
          colors.warn,
          colors.good,
          colors.data,
        ]) {
          expect(swatches, isNot(contains(state)));
        }
      },
    );

    test('$themeName: Bills is no longer near the indigo budget ring', () {
      expect(colors.categories.bills, isNot(equals(colors.data)));
      expect(colors.categories.bills.b, greaterThan(colors.categories.bills.r));
    });
  }

  test(
    'colorToHex round-trips through categoryVisualForNameAndColor for a custom category',
    () {
      const custom = Color(0xFF123456);
      // A name that doesn't match any curated keyword, so resolution falls
      // through to parsing the raw hex - colorToHex's actual usage pattern.
      final visual = categoryVisualForNameAndColor(
        'Custom Bucket',
        colorToHex(custom),
        StaxColors.dark,
      );

      expect(visual.color, custom);
    },
  );

  test('colorToHex formats as an uppercase #RRGGBB string', () {
    expect(colorToHex(const Color(0xFF1FB488)), '#1FB488');
    expect(colorToHex(const Color(0xFFB83ADF)), '#B83ADF');
  });
}
