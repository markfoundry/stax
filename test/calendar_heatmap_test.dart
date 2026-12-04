import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/widgets/calendar_heatmap.dart';

void main() {
  Future<void> pumpHeatmap(
    WidgetTester tester, {
    Currency currency = defaultCurrency,
    ValueChanged<int>? onDayTap,
  }) {
    // July 2026: 31 days, spend only on the 5th (4,80,000 paise = 4,800).
    final daily = List<int>.filled(31, 0)..[4] = 480000;
    return tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarHeatmap(
              year: 2026,
              month: 7,
              dailySpendPaise: daily,
              currency: currency,
              onDayTap: onDayTap ?? (_) {},
              today: DateTime(2026, 7, 9),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a bottom inset from the shell does not stretch the grid', (
    tester,
  ) async {
    // The shell's floating bar reports its height as MediaQuery's bottom
    // padding; a scroll view with no padding of its own would add it.
    Future<double> heightWith(double bottomInset) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(padding: EdgeInsets.only(bottom: bottomInset)),
                child: SingleChildScrollView(
                  child: CalendarHeatmap(
                    year: 2026,
                    month: 7,
                    dailySpendPaise: List<int>.filled(31, 0),
                    currency: defaultCurrency,
                    onDayTap: (_) {},
                    today: DateTime(2026, 7, 9),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(CalendarHeatmap)).height;
    }

    final bare = await heightWith(0);
    expect(await heightWith(84), bare);
  });

  testWidgets('a spend day announces its date and amount, not just a colour', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpHeatmap(tester);

    final cell = tester.getSemantics(
      find.byKey(const ValueKey('heatmap-day-5')),
    );
    expect(cell.label, '5 July, ₹4,800 spent');
    expect(cell.getSemanticsData().flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('a quiet day and today are announced too', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpHeatmap(tester);

    expect(
      tester.getSemantics(find.byKey(const ValueKey('heatmap-day-6'))).label,
      '6 July, no spending',
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('heatmap-day-9'))).label,
      '9 July, no spending, today',
    );
    handle.dispose();
  });

  testWidgets('the spoken amount follows the currency', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpHeatmap(tester, currency: currencyForCode('USD'));

    expect(
      tester.getSemantics(find.byKey(const ValueKey('heatmap-day-5'))).label,
      '5 July, \$4,800 spent',
    );
    handle.dispose();
  });

  testWidgets('the semantic tap action still opens the day', (tester) async {
    final handle = tester.ensureSemantics();
    int? tapped;
    await pumpHeatmap(tester, onDayTap: (d) => tapped = d);

    tester.semantics.tap(find.semantics.byLabel('5 July, ₹4,800 spent'));
    await tester.pump();
    expect(tapped, 5);
    handle.dispose();
  });
}
