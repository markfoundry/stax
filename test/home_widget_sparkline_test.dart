import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/services/home_widget_sparkline.dart';

void main() {
  Future<void> pump(WidgetTester tester, List<int> values) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: HomeWidgetSparkline(
        values: values,
        lineColor: const Color(0xFF8983F2),
        size: const Size(200, 56),
      ),
    ),
  );

  testWidgets('renders without throwing for a normal daily-spend series', (
    tester,
  ) async {
    await pump(tester, [100, 400, 0, 250, 900, 300]);
    expect(find.byType(HomeWidgetSparkline), findsOneWidget);
  });

  testWidgets('renders without throwing for an empty series', (tester) async {
    await pump(tester, []);
    expect(find.byType(HomeWidgetSparkline), findsOneWidget);
  });

  testWidgets('renders without throwing for a single-day series', (
    tester,
  ) async {
    await pump(tester, [500]);
    expect(find.byType(HomeWidgetSparkline), findsOneWidget);
  });

  testWidgets('renders without throwing when every day is zero spend', (
    tester,
  ) async {
    // Every value is 0 - the painter's range/highest math must not divide by
    // zero (a no-spend month, or the 1st of the month before anything's
    // been logged yet).
    await pump(tester, [0, 0, 0]);
    expect(find.byType(HomeWidgetSparkline), findsOneWidget);
  });
}
