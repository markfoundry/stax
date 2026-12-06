// The Activity list on a long history: what it reads from the database and
// how many rows it builds. Numbers are printed so a run shows the cost; the
// assertions are the parts that must not regress.

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/ui/screens/transactions/transactions_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

const _rows = 20000;

/// 20,000 transactions spread evenly over three years ending 20 July 2026,
/// about 18 a day.
Future<int> _seedLongHistory(AppDatabase db) async {
  final cat = (await db.categoryRepository.getAll()).first.id;
  final start = DateTime(2023, 8, 1);
  final spanMinutes = DateTime(2026, 7, 20).difference(start).inMinutes;
  await db.batch((b) {
    b.insertAll(db.transactions, [
      for (var i = 0; i < _rows; i++)
        TransactionsCompanion.insert(
          amountPaise: 1000 + i,
          type: i % 9 == 0 ? TransactionType.income : TransactionType.expense,
          categoryId: cat,
          occurredAt: start.add(Duration(minutes: (spanMinutes * i) ~/ _rows)),
          payee: Value('Payee $i'),
        ),
    ]);
  });
  return cat;
}

int _rowsBuilt() =>
    find.byType(Dismissible, skipOffstage: false).evaluate().length;

void main() {
  setUp(() => appNow = () => DateTime(2026, 7, 20, 12));
  tearDown(() => appNow = DateTime.now);

  test('a month is read from SQL through the occurred_at index', () async {
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    await _seedLongHistory(db);

    final sw = Stopwatch()..start();
    final all = await db.transactionRepository.getAll();
    final allMs = sw.elapsedMilliseconds;
    sw
      ..reset()
      ..start();
    final month = await db.transactionRepository
        .watchInRange(from: DateTime(2026, 7), toExclusive: DateTime(2026, 8))
        .first;
    final monthMs = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print(
      'query: every row $allMs ms (${all.length} rows), '
      'one month $monthMs ms (${month.length} rows)',
    );

    expect(all, hasLength(_rows));
    expect(
      month,
      all.where((t) => t.occurredAt.year == 2026 && t.occurredAt.month == 7),
    );
    // Newest first, like the list.
    for (var i = 1; i < month.length; i++) {
      expect(month[i].occurredAt.isAfter(month[i - 1].occurredAt), isFalse);
    }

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
    // The index also gives the order: no separate sort pass.
    expect(detail, isNot(contains('TEMP B-TREE')));
  });

  test(
    'watchInRange bounds: start included, end excluded, null is open',
    () async {
      final db = openTestDatabase(seed: true);
      addTearDown(db.close);
      final cat = (await db.categoryRepository.getAll()).first.id;
      Future<void> add(String payee, DateTime at) =>
          db.transactionRepository.create(
            TransactionsCompanion.insert(
              amountPaise: 100,
              type: TransactionType.expense,
              categoryId: cat,
              occurredAt: at,
              payee: Value(payee),
            ),
          );
      await add('june-last', DateTime(2026, 6, 30, 23, 59, 59));
      await add('july-first', DateTime(2026, 7));
      await add('july-last', DateTime(2026, 7, 31, 23, 59, 59));
      await add('august-first', DateTime(2026, 8));

      Future<List<String?>> payees({DateTime? from, DateTime? to}) async =>
          (await db.transactionRepository
                  .watchInRange(from: from, toExclusive: to)
                  .first)
              .map((t) => t.payee)
              .toList();

      expect(await payees(from: DateTime(2026, 7), to: DateTime(2026, 8)), [
        'july-last',
        'july-first',
      ]);
      expect(await payees(from: DateTime(2026, 7)), [
        'august-first',
        'july-last',
        'july-first',
      ]);
      expect(await payees(to: DateTime(2026, 7)), ['june-last']);
      expect(await payees(), hasLength(4));
    },
  );

  test('upgrading from schema v7 adds the index and keeps the rows', () async {
    // v8 is v7 plus the index, so a v7 file is today's tables without it.
    final current = openTestDatabase();
    final ddl =
        (await current
                .customSelect(
                  "SELECT sql FROM sqlite_master WHERE type = 'table' "
                  "AND name NOT LIKE 'sqlite_%'",
                )
                .get())
            .map((r) => r.read<String>('sql'))
            .toList();
    await current.close();

    final db = AppDatabase(
      executor: NativeDatabase.memory(
        setup: (raw) {
          for (final sql in ddl) {
            raw.execute(sql);
          }
          raw.execute(
            "INSERT INTO categories (id, name, color, icon, kind) "
            "VALUES (1, 'Food', '#FF7043', 'restaurant', 0)",
          );
          raw.execute(
            'INSERT INTO transactions (amount_paise, type, category_id, '
            'payee, occurred_at, created_at, updated_at) '
            "VALUES (19950, 0, 1, 'Cafe', 1700000000, 1700000000, 1700000000)",
          );
          raw.execute('INSERT INTO settings (id) VALUES (1)');
          raw.execute('PRAGMA user_version = 7');
        },
      ),
    );
    addTearDown(db.close);

    final rows = await db.transactionRepository.getAll();
    expect(rows.single.amountPaise, 19950);
    expect(rows.single.payee, 'Cafe');
    final indexes = await db
        .customSelect(
          "SELECT name, tbl_name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'transactions_occurred_at'",
        )
        .get();
    expect(indexes.single.read<String>('tbl_name'), 'transactions');
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), db.schemaVersion);
  });

  test('a fresh install has the index too', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final indexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'transactions_occurred_at'",
        )
        .get();
    expect(indexes, hasLength(1));
  });

  test('the revision counter moves on a write and carries no rows', () async {
    final db = openTestDatabase(seed: true);
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final cat = (await db.categoryRepository.getAll()).first.id;
    final seen = <int>[];
    container.listen(
      transactionsRevisionProvider,
      (_, next) => seen.add(next.value ?? -1),
      fireImmediately: true,
    );
    await Future<void>.delayed(Duration.zero);
    final before = container.read(transactionsRevisionProvider).value;
    expect(before, 0);

    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 100,
        type: TransactionType.expense,
        categoryId: cat,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(transactionsRevisionProvider).value, 1);
  });

  testWidgets('20,000 transactions: only the days on screen are built', (
    tester,
  ) async {
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    await _seedLongHistory(db);

    // A phone, not the tall surface the other Activity tests use.
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sw = Stopwatch()..start();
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
    final monthMs = sw.elapsedMilliseconds;
    final monthBuilt = _rowsBuilt();

    sw
      ..reset()
      ..start();
    await tester.tap(find.byKey(const ValueKey('txn-all-time-chip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final allMs = sw.elapsedMilliseconds;
    final allBuilt = _rowsBuilt();
    // ignore: avoid_print
    print(
      'widgets: month view $monthMs ms, $monthBuilt rows built; '
      'All time $allMs ms, $allBuilt rows built',
    );

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('txn-summary-scope'))).data,
      'All time',
    );
    // About 18 rows a day: a screenful is a few day cards, never the table.
    expect(monthBuilt, inInclusiveRange(1, 200));
    expect(allBuilt, inInclusiveRange(1, 200));

    // The rest is still reachable: scrolling builds further days.
    final newest = find.text('Payee ${_rows - 1}');
    expect(newest, findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pump();
    expect(newest, findsNothing);
    expect(_rowsBuilt(), inInclusiveRange(1, 200));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('a 199.50 row and its total keep the paise', (tester) async {
    final db = openTestDatabase(seed: true);
    addTearDown(db.close);
    final cat = (await db.categoryRepository.getAll()).first.id;
    for (final paise in [19950, 3333]) {
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: paise,
          type: TransactionType.expense,
          categoryId: cat,
          occurredAt: DateTime(2026, 7, 5, 10, paise % 50),
          payee: Value('P$paise'),
        ),
      );
    }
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

    expect(find.text('−₹199.50'), findsOneWidget);
    expect(find.text('−₹33.33'), findsOneWidget);
    expect(find.text('−₹200'), findsNothing);
    // Day net and the summary: 199.50 + 33.33.
    expect(find.text('−₹232.83'), findsOneWidget);
    expect(find.text('₹232.83'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
