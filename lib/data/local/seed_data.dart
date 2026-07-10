import 'package:drift/drift.dart';

import 'app_database.dart';
import 'enums.dart';

/// Inserts the default categories and accounts. Called once from
/// [AppDatabase]'s `onCreate` migration so a fresh install isn't empty.
Future<void> seedDefaults(AppDatabase db) async {
  await db.batch((batch) {
    _insertDefaultCategories(batch, db);
    _insertDefaultAccounts(batch, db);
  });
}

/// Inserts just the default categories - the category half of
/// [seedDefaults], reused by [AppDatabase.eraseAllData] to reset categories
/// after a wipe without touching (or duplicating) accounts.
Future<void> seedDefaultCategories(AppDatabase db) async {
  await db.batch((batch) => _insertDefaultCategories(batch, db));
}

void _insertDefaultCategories(Batch batch, AppDatabase db) {
  batch.insertAll(db.categories, [
    CategoriesCompanion.insert(
      name: 'Food & Dining',
      color: '#FF7043',
      icon: 'restaurant',
      kind: CategoryKind.expense,
      sortOrder: const Value(0),
    ),
    CategoriesCompanion.insert(
      name: 'Transport',
      color: '#42A5F5',
      icon: 'directions_car',
      kind: CategoryKind.expense,
      sortOrder: const Value(1),
    ),
    CategoriesCompanion.insert(
      name: 'Shopping',
      color: '#AB47BC',
      icon: 'shopping_bag',
      kind: CategoryKind.expense,
      sortOrder: const Value(2),
    ),
    CategoriesCompanion.insert(
      name: 'Groceries',
      color: '#66BB6A',
      icon: 'local_grocery_store',
      kind: CategoryKind.expense,
      sortOrder: const Value(3),
    ),
    CategoriesCompanion.insert(
      name: 'Bills',
      color: '#EF5350',
      icon: 'receipt_long',
      kind: CategoryKind.expense,
      sortOrder: const Value(4),
    ),
    CategoriesCompanion.insert(
      name: 'Health',
      color: '#26A69A',
      icon: 'local_hospital',
      kind: CategoryKind.expense,
      sortOrder: const Value(5),
    ),
    CategoriesCompanion.insert(
      name: 'Entertainment',
      color: '#FFCA28',
      icon: 'movie',
      kind: CategoryKind.expense,
      sortOrder: const Value(6),
    ),
    CategoriesCompanion.insert(
      name: 'Other',
      color: '#78909C',
      icon: 'category',
      kind: CategoryKind.both,
      sortOrder: const Value(7),
    ),
    CategoriesCompanion.insert(
      name: 'Income',
      color: '#3AD13A',
      icon: 'payments',
      kind: CategoryKind.income,
      sortOrder: const Value(8),
    ),
  ]);
}

void _insertDefaultAccounts(Batch batch, AppDatabase db) {
  batch.insertAll(db.accounts, [
    AccountsCompanion.insert(name: 'Cash', type: 'cash', color: '#66BB6A'),
    AccountsCompanion.insert(name: 'UPI', type: 'upi', color: '#42A5F5'),
    AccountsCompanion.insert(name: 'Card', type: 'card', color: '#AB47BC'),
    AccountsCompanion.insert(name: 'Bank', type: 'bank', color: '#26A69A'),
  ]);
}
