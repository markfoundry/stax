import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  CategoriesCompanion food({String name = 'Food'}) => CategoriesCompanion.insert(
    name: name,
    color: '#FF7043',
    icon: 'restaurant',
    kind: CategoryKind.expense,
  );

  test('create + getById round-trips a category', () async {
    final id = await db.categoryRepository.create(food());

    final category = await db.categoryRepository.getById(id);

    expect(category, isNotNull);
    expect(category!.name, 'Food');
    expect(category.kind, CategoryKind.expense);
    expect(category.archived, isFalse);
  });

  test('getById returns null for a missing id', () async {
    expect(await db.categoryRepository.getById(999), isNull);
  });

  test('getAll returns every category ordered by sortOrder', () async {
    await db.categoryRepository.create(
      food(name: 'Second').copyWith(sortOrder: const Value(1)),
    );
    await db.categoryRepository.create(
      food(name: 'First').copyWith(sortOrder: const Value(0)),
    );

    final all = await db.categoryRepository.getAll();

    expect(all.map((c) => c.name), ['First', 'Second']);
  });

  test('watchAll emits a new list whenever a category changes', () async {
    final emissions = <int>[];
    final sub = db.categoryRepository.watchAll().listen(
      (rows) => emissions.add(rows.length),
    );
    addTearDown(sub.cancel);

    await pumpEventQueue();
    await db.categoryRepository.create(food());
    await pumpEventQueue();

    expect(emissions, [0, 1]);
  });

  test('updateCategory persists changed fields', () async {
    final id = await db.categoryRepository.create(food());

    final rows = await db.categoryRepository.updateCategory(
      id,
      const CategoriesCompanion(archived: Value(true)),
    );
    final updated = await db.categoryRepository.getById(id);

    expect(rows, 1);
    expect(updated!.archived, isTrue);
    expect(updated.name, 'Food'); // untouched fields survive a partial write
  });

  test('deleteCategory removes the row', () async {
    final id = await db.categoryRepository.create(food());

    final rows = await db.categoryRepository.deleteCategory(id);

    expect(rows, 1);
    expect(await db.categoryRepository.getById(id), isNull);
  });
}
