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
}
