import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/utils/month_summary.dart';

void main() {
  group('PastMonthSummary', () {
    test('under budget: margin is what was left, used below 1', () {
      const s = PastMonthSummary(spent: 4120000, budget: 5000000);
      expect(s.outcome, MonthOutcome.under);
      expect(s.difference, 880000);
      expect(s.margin, 880000);
      expect(s.used, closeTo(0.824, 1e-9));
    });

    test('over budget: margin is the overshoot, used above 1', () {
      const s = PastMonthSummary(spent: 5210000, budget: 5000000);
      expect(s.outcome, MonthOutcome.over);
      expect(s.difference, -210000);
      expect(s.margin, 210000);
      expect(s.used, closeTo(1.042, 1e-9));
    });

    test('spent exactly the budget is on budget, not over', () {
      const s = PastMonthSummary(spent: 5000000, budget: 5000000);
      expect(s.outcome, MonthOutcome.onBudget);
      expect(s.margin, 0);
      expect(s.used, 1);
    });

    test('no budget has no outcome, margin or used share', () {
      const s = PastMonthSummary(spent: 123400, budget: 0);
      expect(s.hasBudget, isFalse);
      expect(s.outcome, MonthOutcome.noBudget);
      expect(s.difference, 0);
      expect(s.margin, 0);
      expect(s.used, 0);
    });

    test('a month with a budget and nothing spent is fully under', () {
      const s = PastMonthSummary(spent: 0, budget: 100000);
      expect(s.outcome, MonthOutcome.under);
      expect(s.margin, 100000);
      expect(s.used, 0);
    });
  });
}
