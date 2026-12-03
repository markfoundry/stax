// The filter sheet's amount fields: same amount parsing as every other
// amount field, decimals accepted, negatives impossible, and a value that
// can't be applied is refused rather than silently dropped.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/screens/transactions/transaction_filter_sheet.dart';
import 'package:stax/ui/screens/transactions/transaction_filters.dart';
import 'package:stax/ui/theme/app_theme.dart';

void main() {
  group('parseFilterAmount', () {
    test('blank is valid and means no constraint', () {
      expect(parseFilterAmount(''), (paise: null, valid: true));
      expect(parseFilterAmount('  '), (paise: null, valid: true));
    });

    test('accepts whole and decimal amounts', () {
      expect(parseFilterAmount('50'), (paise: 5000, valid: true));
      expect(parseFilterAmount('50.5'), (paise: 5050, valid: true));
      expect(parseFilterAmount('1,50'), (paise: 150, valid: true));
    });

    test('text that is not an amount is invalid', () {
      expect(parseFilterAmount('.'), (paise: null, valid: false));
      expect(parseFilterAmount(','), (paise: null, valid: false));
    });

    test('a zero minimum is no minimum, a zero maximum stays', () {
      expect(parseFilterAmount('0', isMin: true), (paise: null, valid: true));
      expect(parseFilterAmount('0'), (paise: 0, valid: true));
    });
  });

  group('filter sheet', () {
    TransactionFilters? applied;

    Future<void> openSheet(
      WidgetTester tester, {
      TransactionFilters current = TransactionFilters.empty,
    }) async {
      applied = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  applied = await showTransactionFilterSheet(
                    context,
                    current: current,
                    categories: const [],
                    accounts: const [],
                    tags: const [],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> apply(WidgetTester tester) async {
      await tester.ensureVisible(
        find.byKey(const ValueKey('filter-apply-btn')),
      );
      await tester.tap(find.byKey(const ValueKey('filter-apply-btn')));
      await tester.pumpAndSettle();
    }

    testWidgets('a decimal min and max are applied and counted as one group', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('filter-min-field')),
        '50.5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('filter-max-field')),
        '1,200',
      );
      await apply(tester);

      expect(applied, isNotNull);
      expect(applied!.minAmountPaise, 5050);
      expect(applied!.maxAmountPaise, 120000);
      expect(applied!.activeGroupCount, 1);
    });

    testWidgets('a minus sign cannot be typed or pasted', (tester) async {
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('filter-min-field')),
        '-500',
      );
      await apply(tester);

      expect(applied!.minAmountPaise, 50000);
    });

    testWidgets('an unparseable amount is refused with a message', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('filter-min-field')),
        '.',
      );
      await apply(tester);

      expect(applied, isNull);
      expect(find.text('Enter an amount'), findsOneWidget);
      expect(find.text('Filters'), findsOneWidget);
    });

    testWidgets('max below min is refused', (tester) async {
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('filter-min-field')),
        '500',
      );
      await tester.enterText(
        find.byKey(const ValueKey('filter-max-field')),
        '100',
      );
      await apply(tester);

      expect(applied, isNull);
      expect(find.text('Max is below min'), findsOneWidget);
    });

    testWidgets('reopening keeps paise instead of truncating to rupees', (
      tester,
    ) async {
      await openSheet(
        tester,
        current: const TransactionFilters(minAmountPaise: 5050),
      );
      expect(find.text('50.5'), findsOneWidget);
      await apply(tester);

      expect(applied!.minAmountPaise, 5050);
    });
  });
}
