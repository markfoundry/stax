// WCAG 2.2 AA guard for the redesign's text roles: every token that renders
// text must hold 4.5:1 on both card surfaces, in both themes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_colors.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  for (final entry in {
    'dark': StaxColors.dark,
    'light': StaxColors.light,
  }.entries) {
    final c = entry.value;
    final roles = {
      'ink': c.ink,
      'ink2': c.ink2,
      'ink3': c.ink3,
      'good': c.good,
      'goodInk': c.goodInk,
      'warn': c.warn,
      'crit': c.crit,
      'data': c.data,
    };

    for (final surface in {'card': c.card, 'card2': c.card2}.entries) {
      for (final role in roles.entries) {
        test('${entry.key}: ${role.key} >= 4.5:1 on ${surface.key}', () {
          expect(
            contrast(role.value, surface.value),
            greaterThanOrEqualTo(4.5),
          );
        });
      }
    }

    test('${entry.key}: brand text >= 4.5:1 on bg and card', () {
      expect(contrast(c.brand, c.bg), greaterThanOrEqualTo(4.5));
      expect(contrast(c.brand, c.card), greaterThanOrEqualTo(4.5));
      expect(contrast(c.brandOn, c.brand), greaterThanOrEqualTo(4.5));
    });

    test('${entry.key}: past trend bars >= 3:1 on card', () {
      expect(contrast(c.dataPast, c.card), greaterThanOrEqualTo(3.0));
    });

    test('${entry.key}: no category reads as the over-budget color', () {
      expect(c.categories.swatches, isNot(contains(c.crit)));
      expect(c.categories.other, isNot(equals(c.crit)));
    });
  }
}
