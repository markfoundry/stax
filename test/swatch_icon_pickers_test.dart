import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/swatch_icon_pickers.dart';

void main() {
  const swatches = [Color(0xFFE53935), Color(0xFF43A047), Color(0xFF1E88E5)];

  group('nearestSwatch', () {
    test('an exact match wins', () {
      expect(nearestSwatch(swatches, const Color(0xFF43A047)), swatches[1]);
    });

    test('a retuned hex falls to the closest swatch', () {
      expect(nearestSwatch(swatches, const Color(0xFFE63B37)), swatches[0]);
      expect(nearestSwatch(swatches, const Color(0xFF2A90E8)), swatches[2]);
    });

    test('an empty palette has no match', () {
      expect(nearestSwatch(const [], const Color(0xFF000000)), isNull);
    });
  });

  testWidgets(
    'a saved colour that is no longer in the palette still rings one',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ColorSwatchPicker(
              swatches: swatches,
              selected: const Color(
                0xFF45A249,
              ), // close to the green, not equal
              onSelected: (_) {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.check), findsOneWidget);
    },
  );

  group('tap targets and semantics', () {
    testWidgets('every colour swatch has a 48dp target and a spoken label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ColorSwatchPicker(
              swatches: swatches,
              selected: swatches[1],
              onSelected: (_) {},
            ),
          ),
        ),
      );

      for (var i = 0; i < swatches.length; i++) {
        final size = tester.getSize(find.byKey(ValueKey('color-swatch-$i')));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(
        tester.getSemantics(find.byKey(const ValueKey('color-swatch-1'))),
        matchesSemantics(
          label: 'Color 2 of 3',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasEnabledState: false,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(const ValueKey('color-swatch-0'))).label,
        'Color 1 of 3',
      );
      handle.dispose();
    });

    testWidgets('tapping the empty margin of a swatch still selects it', (
      tester,
    ) async {
      Color? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ColorSwatchPicker(
              swatches: swatches,
              selected: swatches[0],
              onSelected: (c) => picked = c,
            ),
          ),
        ),
      );

      final box = find.byKey(const ValueKey('color-swatch-2'));
      // 2dp in from the corner of the 48dp box: outside the 38dp circle.
      await tester.tapAt(tester.getTopLeft(box) + const Offset(2, 2));
      expect(picked, swatches[2]);
    });

    testWidgets('every icon has a 48dp target and a spoken label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              child: CuratedIconPicker(
                selectedKey: 'restaurant',
                swatchColor: swatches[0],
                onSelected: (k) => picked = k,
              ),
            ),
          ),
        ),
      );

      final grocery = find.byKey(
        const ValueKey('icon-option-local_grocery_store'),
      );
      final size = tester.getSize(grocery);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(tester.getSemantics(grocery).label, 'Local grocery store');
      expect(
        tester.getSemantics(
          find.byKey(const ValueKey('icon-option-restaurant')),
        ),
        matchesSemantics(
          label: 'Restaurant',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(grocery);
      expect(picked, 'local_grocery_store');
      handle.dispose();
    });

    test('iconLabel spaces out and capitalises a key', () {
      expect(iconLabel('local_grocery_store'), 'Local grocery store');
      expect(iconLabel('movie'), 'Movie');
    });
  });
}
