// suggestBudgets / suggestionWindow: integer paise only, average over the last
// complete months, rounded UP to INR 500, small and excluded categories left
// out.

import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/services/budget_suggestions.dart';

CategorySpend spend(int id, String name, int paise) => CategorySpend(
  categoryId: id,
  categoryName: name,
  categoryColor: '#FF7043',
  totalPaise: paise,
);

/// INR in paise.
int rs(int rupees) => rupees * 100;

void main() {
  group('suggestBudgets', () {
    test('averages over the months and keeps an exact multiple as is', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Food', rs(14000))],
          [spend(1, 'Food', rs(15000))],
          [spend(1, 'Food', rs(16000))],
        ],
      );

      expect(result, hasLength(1));
      expect(result.single.categoryName, 'Food');
      expect(result.single.averagePaise, rs(15000));
      expect(result.single.suggestedPaise, rs(15000));
    });

    test('rounds up to the next 500, never down', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Food', rs(12010))],
          [spend(1, 'Food', rs(12010))],
          [spend(1, 'Food', rs(12010))],
        ],
      );
      expect(result.single.suggestedPaise, rs(12500));
    });

    test('a category missing from some months is averaged down', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Travel', rs(3000))],
          const [],
          const [],
        ],
      );
      expect(result.single.averagePaise, rs(1000));
      expect(result.single.suggestedPaise, rs(1000));
    });

    test('a fraction of a paise over a step still rounds up', () {
      // Total 300001 over 3 months: the average is 100000.33, so truncating it
      // first would wrongly land on 100000; the cap must be the next step.
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Food', 100001)],
          [spend(1, 'Food', 100000)],
          [spend(1, 'Food', 100000)],
        ],
      );
      expect(result.single.averagePaise, 100000);
      expect(result.single.suggestedPaise, 150000);
    });

    test('skips categories averaging under the floor, keeps the boundary', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Tiny', 19999), spend(2, 'Edge', 20000)],
          [spend(1, 'Tiny', 19999), spend(2, 'Edge', 20000)],
          [spend(1, 'Tiny', 19999), spend(2, 'Edge', 20000)],
        ],
      );
      expect(result.map((s) => s.categoryName), ['Edge']);
      // INR 200 average -> the first step above, INR 500.
      expect(result.single.suggestedPaise, rs(500));
    });

    test('leaves out excluded categories', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Food', rs(9000)), spend(2, 'Bills', rs(4000))],
        ],
        excludeCategoryIds: {2},
      );
      expect(result.map((s) => s.categoryId), [1]);
    });

    test('largest first, capped at the max count', () {
      final month = [
        for (var i = 1; i <= 10; i++) spend(i, 'Cat $i', rs(1000 * i)),
      ];
      final result = suggestBudgets(monthlySpend: [month], maxCount: 8);

      expect(result, hasLength(8));
      expect(result.first.categoryName, 'Cat 10');
      expect(result.last.categoryName, 'Cat 3');
      expect(
        result.map((s) => s.suggestedPaise),
        orderedEquals(
          [...result.map((s) => s.suggestedPaise)]..sort((a, b) => b - a),
        ),
      );
    });

    test('with a single month it is that month, rounded up', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Food', rs(4300))],
        ],
      );
      expect(result.single.suggestedPaise, rs(4500));
    });

    test('no months, or months with nothing spent, suggest nothing', () {
      expect(suggestBudgets(monthlySpend: const []), isEmpty);
      expect(suggestBudgets(monthlySpend: [const [], const []]), isEmpty);
    });

    test('ignores zero and negative totals', () {
      final result = suggestBudgets(
        monthlySpend: [
          [spend(1, 'Zero', 0), spend(2, 'Neg', -500000)],
        ],
      );
      expect(result, isEmpty);
    });
  });

  group('suggestionWindow', () {
    List<String> labels(List<YearMonth> w) => [
      for (final m in w) '${m.year}-${m.month}',
    ];

    test('is the three complete months before the current one', () {
      final window = suggestionWindow(
        viewed: (year: 2026, month: 11),
        current: (year: 2026, month: 11),
        firstTransactionAt: DateTime(2025, 1, 1),
      );
      expect(labels(window), ['2026-8', '2026-9', '2026-10']);
    });

    test('crosses the year for a January', () {
      final window = suggestionWindow(
        viewed: (year: 2027, month: 1),
        current: (year: 2027, month: 1),
        firstTransactionAt: DateTime(2025, 1, 1),
      );
      expect(labels(window), ['2026-10', '2026-11', '2026-12']);
    });

    test('is the months before a past month being viewed', () {
      final window = suggestionWindow(
        viewed: (year: 2026, month: 8),
        current: (year: 2026, month: 11),
        firstTransactionAt: DateTime(2025, 1, 1),
      );
      expect(labels(window), ['2026-5', '2026-6', '2026-7']);
    });

    test('never counts a month that has not finished', () {
      final window = suggestionWindow(
        viewed: (year: 2026, month: 12),
        current: (year: 2026, month: 11),
        firstTransactionAt: DateTime(2025, 1, 1),
      );
      expect(labels(window), ['2026-8', '2026-9', '2026-10']);
    });

    test('starts at the first transaction, not before', () {
      final window = suggestionWindow(
        viewed: (year: 2026, month: 11),
        current: (year: 2026, month: 11),
        firstTransactionAt: DateTime(2026, 10, 15),
      );
      expect(labels(window), ['2026-10']);
    });

    test('is empty with no history or only the current month', () {
      expect(
        suggestionWindow(
          viewed: (year: 2026, month: 11),
          current: (year: 2026, month: 11),
          firstTransactionAt: null,
        ),
        isEmpty,
      );
      expect(
        suggestionWindow(
          viewed: (year: 2026, month: 11),
          current: (year: 2026, month: 11),
          firstTransactionAt: DateTime(2026, 11, 3),
        ),
        isEmpty,
      );
    });
  });
}
