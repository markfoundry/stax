import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  tearDown(() => appNow = DateTime.now);

  group('month math', () {
    test('compareMonths orders across years', () {
      expect(compareMonths((year: 2026, month: 3), (year: 2026, month: 3)), 0);
      expect(
        compareMonths((year: 2025, month: 12), (year: 2026, month: 1)),
        lessThan(0),
      );
      expect(
        compareMonths((year: 2026, month: 2), (year: 2025, month: 12)),
        greaterThan(0),
      );
    });

    test('shiftMonth rolls the year both ways', () {
      expect(shiftMonth((year: 2026, month: 1), -1), (year: 2025, month: 12));
      expect(shiftMonth((year: 2026, month: 12), 1), (year: 2027, month: 1));
      expect(shiftMonth((year: 2026, month: 11), -11), (year: 2025, month: 12));
      expect(shiftMonth((year: 2026, month: 6), 0), (year: 2026, month: 6));
      expect(shiftMonth((year: 2026, month: 1), -13), (year: 2024, month: 12));
    });

    test('isPastMonth is strict', () {
      const now = (year: 2026, month: 11);
      expect(isPastMonth((year: 2026, month: 10), now), isTrue);
      expect(isPastMonth((year: 2025, month: 12), now), isTrue);
      expect(isPastMonth(now, now), isFalse);
      expect(isPastMonth((year: 2026, month: 12), now), isFalse);
    });

    test('bounds run from the earliest month to the current one', () {
      const now = (year: 2026, month: 11);
      final b = monthBounds(earliest: (year: 2026, month: 8), current: now);
      expect(b.min, (year: 2026, month: 8));
      expect(b.max, now);
    });

    test('no transactions, or a first one in the future, leaves only now', () {
      const now = (year: 2026, month: 11);
      expect(monthBounds(earliest: null, current: now).min, now);
      expect(monthBounds(earliest: now, current: now).min, now);
      expect(
        monthBounds(earliest: (year: 2027, month: 2), current: now).min,
        now,
      );
    });

    test('clampToBounds pulls a month inside', () {
      final b = monthBounds(
        earliest: (year: 2026, month: 8),
        current: (year: 2026, month: 11),
      );
      expect(clampToBounds((year: 2020, month: 1), b), b.min);
      expect(clampToBounds((year: 2027, month: 1), b), b.max);
      expect(clampToBounds((year: 2026, month: 9), b), (year: 2026, month: 9));
    });
  });

  group('selected month', () {
    late AppDatabase db;
    late ProviderContainer c;
    late int foodId;

    setUp(() async {
      appNow = () => DateTime(2026, 11, 15, 10);
      db = openTestDatabase(seed: true);
      foodId = (await db.categoryRepository.getAll()).first.id;
      c = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });

    tearDown(() async {
      c.dispose();
      await db.close();
    });

    Future<void> spend(DateTime at) => db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 1000,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: at,
      ),
    );

    /// Lets the earliest-month stream deliver its latest value.
    Future<void> settle() async {
      c.listen(earliestMonthProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    SelectedMonth notifier() => c.read(selectedMonthProvider.notifier);
    MonthKey selected() => c.read(selectedMonthProvider);

    test('starts on the current month', () {
      expect(selected(), (year: 2026, month: 11));
      expect(c.read(selectedMonthIsPastProvider), isFalse);
    });

    test('with no transactions there is nowhere to page', () async {
      await settle();
      notifier().shift(-1);
      expect(selected(), (year: 2026, month: 11));
    });

    test('pages back to the earliest transaction month and stops', () async {
      await spend(DateTime(2026, 8, 20));
      await settle();

      notifier().shift(-1);
      expect(selected(), (year: 2026, month: 10));
      expect(c.read(selectedMonthIsPastProvider), isTrue);
      notifier()
        ..shift(-1)
        ..shift(-1);
      expect(selected(), (year: 2026, month: 8));

      notifier().shift(-1);
      expect(selected(), (year: 2026, month: 8), reason: 'no earlier data');
    });

    test('never pages past the current month', () async {
      await spend(DateTime(2026, 8, 20));
      await settle();

      notifier().shift(1);
      expect(selected(), (year: 2026, month: 11));
      notifier().select((year: 2027, month: 3));
      expect(selected(), (year: 2026, month: 11));
    });

    test('select clamps a month before the first transaction', () async {
      await spend(DateTime(2025, 12, 3));
      await settle();

      notifier().select((year: 2020, month: 1));
      expect(selected(), (year: 2025, month: 12));
      notifier().select((year: 2026, month: 4));
      expect(selected(), (year: 2026, month: 4));
    });

    test('pages across a year boundary', () async {
      await spend(DateTime(2025, 11, 3));
      appNow = () => DateTime(2026, 1, 10);
      c.read(currentMonthProvider.notifier).syncToNow();
      await settle();

      notifier().shift(-1);
      expect(selected(), (year: 2025, month: 12));
      notifier().shift(-1);
      expect(selected(), (year: 2025, month: 11));
    });

    test('an older transaction added later widens the range', () async {
      await spend(DateTime(2026, 10, 2));
      await settle();
      notifier().select((year: 2026, month: 9));
      expect(selected(), (year: 2026, month: 10));

      await spend(DateTime(2026, 6, 2));
      await settle();
      notifier().select((year: 2026, month: 6));
      expect(selected(), (year: 2026, month: 6));
    });

    test('jumpToCurrent returns from a past month', () async {
      await spend(DateTime(2026, 8, 20));
      await settle();
      notifier().select((year: 2026, month: 9));
      expect(selected(), (year: 2026, month: 9));

      notifier().jumpToCurrent();
      expect(selected(), (year: 2026, month: 11));
      expect(c.read(selectedMonthIsPastProvider), isFalse);
    });

    test('a resume inside the same month keeps the browsed month', () async {
      await spend(DateTime(2026, 8, 20));
      await settle();
      notifier().select((year: 2026, month: 9));

      appNow = () => DateTime(2026, 11, 30, 23, 59);
      c.read(currentMonthProvider.notifier).syncToNow();
      expect(selected(), (year: 2026, month: 9));
    });

    test(
      'the rollover resets a browsed month to the new current one',
      () async {
        await spend(DateTime(2026, 8, 20));
        await settle();
        notifier().select((year: 2026, month: 9));

        appNow = () => DateTime(2026, 12, 1, 0, 0, 3);
        c.read(currentMonthProvider.notifier).syncToNow();
        expect(selected(), (year: 2026, month: 12));
        expect(c.read(selectedMonthIsPastProvider), isFalse);
        // And the new month is now the upper bound.
        expect(c.read(monthBoundsProvider).max, (year: 2026, month: 12));
      },
    );

    test('browsing never moves the current month', () async {
      await spend(DateTime(2026, 8, 20));
      await settle();
      notifier().select((year: 2026, month: 9));
      expect(c.read(currentMonthProvider), (year: 2026, month: 11));
    });
  });
}
