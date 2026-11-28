import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_colors.dart';
import 'package:stax/ui/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

// The Undo action on a snackbar was a dark olive on the dark card (about 1.3:1).
void main() {
  for (final (name, theme, colors) in [
    ('dark', AppTheme.dark, StaxColors.dark),
    ('light', AppTheme.light, StaxColors.light),
  ]) {
    test('$name: the snackbar action is readable on the snackbar', () {
      final snack = theme.snackBarTheme;
      expect(snack.actionTextColor, colors.brand);
      expect(
        _contrast(snack.actionTextColor!, snack.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}
