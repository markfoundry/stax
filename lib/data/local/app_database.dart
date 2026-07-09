import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'daos/account_repository.dart';
import 'daos/budget_repository.dart';
import 'daos/category_repository.dart';
import 'daos/recurring_rule_repository.dart';
import 'daos/transaction_repository.dart';
import 'enums.dart';
import 'seed_data.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// The app's single drift database. Holds every table and exposes one DAO
/// ("repository") per aggregate for CRUD + query access.
@DriftDatabase(
  tables: [
    Categories,
    Accounts,
    Transactions,
    Budgets,
    RecurringRules,
    Tags,
    TransactionTags,
  ],
  daos: [
    CategoryRepository,
    AccountRepository,
    TransactionRepository,
    BudgetRepository,
    RecurringRuleRepository,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// [executor] defaults to a lazily-opened file in the app's documents
  /// directory. Tests pass an in-memory `NativeDatabase.memory()` instead.
  ///
  /// [seedOnCreate] controls whether the default categories/accounts are
  /// inserted the first time the schema is created (see [seedDefaults]).
  /// Tests that want a blank slate can set this to false.
  AppDatabase({QueryExecutor? executor, this.seedOnCreate = true})
    : super(executor ?? _openConnection());

  final bool seedOnCreate;

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      if (seedOnCreate) {
        await seedDefaults(this);
      }
    },
    beforeOpen: (details) async {
      // drift doesn't enable FK enforcement by default; the schema relies
      // on it for restrict/cascade/set-null behavior on delete.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File(p.join(dbFolder.path, 'stax.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }
}
