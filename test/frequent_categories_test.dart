import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 28, 12);

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  Future<int> category(
    String name, {
    CategoryKind kind = CategoryKind.expense,
    bool archived = false,
  }) => db.categoryRepository.create(
    CategoriesCompanion.insert(
      name: name,
      color: '#FF7043',
      icon: 'tag',
      kind: kind,
      archived: Value(archived),
    ),
  );

  Future<void> spend(
    int categoryId,
    int times, {
    Duration ago = const Duration(days: 2),
    TransactionType type = TransactionType.expense,
  }) async {
    for (var i = 0; i < times; i++) {
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 10000,
          type: type,
          categoryId: categoryId,
          occurredAt: now.subtract(ago),
        ),
      );
    }
  }

  Future<List<String>> frequent(TransactionType type, {int limit = 3}) async {
    final rows = await db.categoryRepository
        .watchFrequentCategories(type, now: now, limit: limit)
        .first;
    return [for (final c in rows) c.name];
  }

  test('is empty with no history', () async {
    await category('Food');

    expect(await frequent(TransactionType.expense), isEmpty);
  });

  test('ranks by how many transactions in the window', () async {
    final food = await category('Food');
    final travel = await category('Travel');
    final bills = await category('Bills');
    await spend(food, 2);
    await spend(travel, 5);
    await spend(bills, 3);

    expect(await frequent(TransactionType.expense), [
      'Travel',
      'Bills',
      'Food',
    ]);
  });

  test('keeps at most three', () async {
    for (final (index, name) in ['A', 'B', 'C', 'D'].indexed) {
      await spend(await category(name), 4 - index);
    }

    expect(await frequent(TransactionType.expense), ['A', 'B', 'C']);
    expect(await frequent(TransactionType.expense, limit: 2), ['A', 'B']);
  });

  test('ties go to the most recent use, then the name', () async {
    final stale = await category('Alpha');
    final fresh = await category('Zulu');
    final tieB = await category('Beta');
    final tieA = await category('alpine');
    await spend(stale, 2, ago: const Duration(days: 9));
    await spend(fresh, 2, ago: const Duration(days: 1));
    await spend(tieB, 1, ago: const Duration(days: 5));
    await spend(tieA, 1, ago: const Duration(days: 5));

    expect(await frequent(TransactionType.expense, limit: 4), [
      'Zulu',
      'Alpha',
      'alpine',
      'Beta',
    ]);
  });

  test('only counts the last 30 days', () async {
    final recent = await category('Recent');
    final edge = await category('Edge');
    final old = await category('Old');
    await spend(recent, 1, ago: const Duration(days: 29));
    await spend(edge, 1, ago: const Duration(days: 30));
    await spend(old, 9, ago: const Duration(days: 31));

    expect(await frequent(TransactionType.expense), ['Recent', 'Edge']);
  });

  test('keeps expense and income apart', () async {
    final food = await category('Food');
    final salary = await category('Salary', kind: CategoryKind.income);
    final both = await category('Refunds', kind: CategoryKind.both);
    await spend(food, 3);
    await spend(salary, 2, type: TransactionType.income);
    await spend(both, 4, type: TransactionType.income);
    await spend(both, 1);

    expect(await frequent(TransactionType.expense), ['Food', 'Refunds']);
    expect(await frequent(TransactionType.income), ['Refunds', 'Salary']);
  });

  test('never offers a category the type cannot use', () async {
    final salary = await category('Salary', kind: CategoryKind.income);
    final food = await category('Food');
    await spend(salary, 5);
    await spend(food, 1, type: TransactionType.income);

    expect(await frequent(TransactionType.expense), isEmpty);
    expect(await frequent(TransactionType.income), isEmpty);
  });

  test('skips archived categories', () async {
    final live = await category('Live');
    final gone = await category('Gone', archived: true);
    await spend(live, 1);
    await spend(gone, 8);

    expect(await frequent(TransactionType.expense), ['Live']);
  });

  test('re-ranks when a transaction is saved', () async {
    final food = await category('Food');
    final travel = await category('Travel');
    await spend(food, 2);
    await spend(travel, 1);

    final stream = db.categoryRepository.watchFrequentCategories(
      TransactionType.expense,
      now: now,
    );
    final emissions = <List<String>>[];
    final sub = stream.listen(
      (rows) => emissions.add([for (final c in rows) c.name]),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await spend(travel, 3);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await sub.cancel();

    expect(emissions.first, ['Food', 'Travel']);
    expect(emissions.last, ['Travel', 'Food']);
  });
}
