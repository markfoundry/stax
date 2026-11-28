// The Insights donut shows the month total in full, in the same format as the
// header above it, shrinking to fit the ring rather than compacting.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/utils/formatters.dart';
import 'package:stax/ui/widgets/category_donut.dart';

void main() {
  group('CategoryDonutCard centre', () {
    CategorySpend spend(int paise) => CategorySpend(
      categoryId: 1,
      categoryName: 'Food & Dining',
      categoryColor: '#FF7043',
      totalPaise: paise,
    );

    Future<void> pumpDonut(
      WidgetTester tester,
      int paise, {
      Currency currency = defaultCurrency,
      double textScale = 1,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Center(
                child: CategoryDonutCard(
                  spend: [spend(paise)],
                  currency: currency,
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('shows the full amount in the header format', (tester) async {
      await pumpDonut(tester, 1099800);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('₹10,998'), findsOneWidget);
      expect(find.text('₹11k'), findsNothing);
    });

    testWidgets('a long amount shrinks to fit inside the ring', (tester) async {
      await pumpDonut(tester, 123456700, textScale: 1.5);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);

      final text = find.text(formatRupees(123456700));
      expect(text, findsOneWidget);
      // Inside the 168dp donut, within the ring's hole.
      final box = tester.getRect(text);
      final donut = tester.getRect(find.byType(CategoryDonut));
      expect(box.width, lessThanOrEqualTo(donut.width - 48));
      expect(donut.contains(box.topLeft), isTrue);
      expect(donut.contains(box.bottomRight), isTrue);
    });

    testWidgets('follows the currency format', (tester) async {
      const usd = Currency(
        code: 'USD',
        symbol: r'$',
        name: 'US Dollar',
        grouping: CurrencyGrouping.western,
      );
      await pumpDonut(tester, 123456700, currency: usd);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(r'$1,234,567'), findsOneWidget);
    });
  });
}
