// The Activity list on a long history: what it reads from the database, how
// many rows it builds, and exactly which instants a month covers.

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/transactions/transactions_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int cat;

  setUp(() async {
    appNow = () => DateTime(2026, 7, 20, 12);
    db = openTestDatabase(seed: true);
    cat = (await db.categoryRepository.getAll()).first.id;
  });
  tearDown(() {
    appNow = DateTime.now;
    return db.close();
  });

  TransactionsCompanion tx(String payee, DateTime at, {int paise = 1000}) =>
      TransactionsCompanion.insert(
        amountPaise: paise,
        type: TransactionType.expense,
        categoryId: cat,
        occurredAt: at,
        payee: Value(payee),
      );

  Future<void> pumpActivity(WidgetTester tester) async {
    // A phone, not the tall surface the other Activity tests use.
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const TransactionsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  test('a month is read through the occurred_at index, with no sort', () async {
    final plan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT * FROM transactions '
          'WHERE occurred_at >= ? AND occurred_at < ? '
          'ORDER BY occurred_at DESC',
          variables: [
            Variable.withDateTime(DateTime(2026, 7)),
            Variable.withDateTime(DateTime(2026, 8)),
          ],
        )
        .get();
    final detail = plan.map((r) => r.read<String>('detail')).join(' | ');
    expect(detail, contains('USING INDEX transactions_occurred_at'));
    expect(detail, isNot(contains('TEMP B-TREE')));
  });

  testWidgetsThenUnmount('20,000 transactions: only a screenful is built', (
    tester,
  ) async {
    // Three years ending today, about 18 a day.
    const rows = 20000;
    final start = DateTime(2023, 8, 1);
    final span = DateTime(2026, 7, 20).difference(start).inMinutes;
    await db.batch(
      (b) => b.insertAll(db.transactions, [
        for (var i = 0; i < rows; i++)
          tx('Payee $i', start.add(Duration(minutes: (span * i) ~/ rows))),
      ]),
    );
    int built() =>
        find.byType(Dismissible, skipOffstage: false).evaluate().length;

    await pumpActivity(tester);
    expect(built(), inInclusiveRange(1, 200));

    await tester.tap(find.byKey(const ValueKey('txn-all-time-chip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(built(), inInclusiveRange(1, 200));
    expect(find.text('Payee ${rows - 1}'), findsOneWidget);

    // The rest is still reachable: scrolling builds further days.
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pump();
    expect(find.text('Payee ${rows - 1}'), findsNothing);
    expect(built(), inInclusiveRange(1, 200));
  });

  // A month is [first day 00:00:00, next month's first day 00:00:00) in
  // local time: 30 and 31 day months, a leap February, and December (which
  // rolls into the next year).
  for (final (year, month) in [(2026, 4), (2026, 7), (2028, 2), (2026, 12)]) {
    testWidgetsThenUnmount('$year-$month shows its first and last second, and '
        'nothing from the months beside it', (tester) async {
      appNow = () => DateTime(year, month, 10, 12);
      final first = DateTime(year, month);
      final next = DateTime(year, month + 1);
      await db.batch(
        (b) => b.insertAll(db.transactions, [
          tx('before', first.subtract(const Duration(seconds: 1))),
          tx('first-second', first, paise: 19950),
          tx('last-second', next.subtract(const Duration(seconds: 1))),
          tx('after', next),
        ]),
      );

      await pumpActivity(tester);

      expect(find.text('first-second'), findsOneWidget);
      expect(find.text('last-second'), findsOneWidget);
      expect(find.text('before'), findsNothing);
      expect(find.text('after'), findsNothing);
      // Exactly those two rows, to the paise: 199.50 + 10.00.
      // (the row and its day's net both read 199.50, not 200)
      expect(find.text('−₹199.50'), findsNWidgets(2));
      expect(find.text('₹209.50'), findsOneWidget);
    });
  }
}
