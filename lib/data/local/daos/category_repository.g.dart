// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'category_repository.dart';

// ignore_for_file: type=lint
mixin _$CategoryRepositoryMixin on DatabaseAccessor<AppDatabase> {
  $CategoriesTable get categories => attachedDatabase.categories;
  CategoryRepositoryManager get managers => CategoryRepositoryManager(this);
}

class CategoryRepositoryManager {
  final _$CategoryRepositoryMixin _db;
  CategoryRepositoryManager(this._db);
  $$CategoriesTableTableManager get categories =>
      $$CategoriesTableTableManager(_db.attachedDatabase, _db.categories);
}
