import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'category_repository.g.dart';

@DriftAccessor(tables: [Categories])
class CategoryRepository extends DatabaseAccessor<AppDatabase>
    with _$CategoryRepositoryMixin {
  CategoryRepository(super.db);

  Future<int> create(CategoriesCompanion entry) =>
      into(categories).insert(entry);

  Future<Category?> getById(int id) =>
      (select(categories)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<List<Category>> getAll() =>
      (select(categories)..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
          .get();

  Stream<List<Category>> watchAll() =>
      (select(categories)..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
          .watch();

  Future<int> updateCategory(int id, CategoriesCompanion entry) =>
      (update(categories)..where((c) => c.id.equals(id))).write(entry);

  Future<int> deleteCategory(int id) =>
      (delete(categories)..where((c) => c.id.equals(id))).go();
}
