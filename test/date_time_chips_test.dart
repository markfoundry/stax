import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/screens/add/date_time_chips.dart';
import 'package:stax/ui/theme/app_theme.dart';

void main() {
  final now = DateTime(2026, 12, 4, 12, 30);
  const keys = [
    'add-date-chip-today',
    'add-date-chip-yesterday',
    'add-date-chip-pick',
    'add-time-chip',
  ];

  Future<Map<String, int>> pump(WidgetTester tester) async {
    final taps = {for (final k in keys) k: 0};
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: DateTimeChips(
            value: now,
            now: now,
            onToday: () =>
                taps['add-date-chip-today'] = taps['add-date-chip-today']! + 1,
            onYesterday: () => taps['add-date-chip-yesterday'] =
                taps['add-date-chip-yesterday']! + 1,
            onPickDate: () =>
                taps['add-date-chip-pick'] = taps['add-date-chip-pick']! + 1,
            onPickTime: () =>
                taps['add-time-chip'] = taps['add-time-chip']! + 1,
          ),
        ),
      ),
    );
    return taps;
  }

  Finder pillOf(String key) => find
      .descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Material),
      )
      .first;

  testWidgets('chips are 36dp squarish pills inside a 48dp tap area', (
    tester,
  ) async {
    await pump(tester);

    for (final key in keys) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        48,
        reason: '$key tap area',
      );
      expect(tester.getSize(pillOf(key)).height, 36, reason: '$key pill');
      final shape = tester.widget<Material>(pillOf(key)).shape;
      expect(shape, isA<RoundedRectangleBorder>(), reason: key);
      expect(
        (shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(12),
        reason: key,
      );
    }
  });

  testWidgets('a tap on the pill, or on the band around it, fires once', (
    tester,
  ) async {
    final taps = await pump(tester);

    for (final key in keys) {
      final centre = tester.getCenter(find.byKey(ValueKey(key)));
      await tester.tapAt(centre);
      expect(taps[key], 1, reason: '$key pill');
      // 21dp from the centre: outside the 36dp pill, inside the 48dp area.
      await tester.tapAt(centre + const Offset(0, 21));
      expect(taps[key], 2, reason: '$key band below');
      await tester.tapAt(centre - const Offset(0, 21));
      expect(taps[key], 3, reason: '$key band above');
    }
  });
}
