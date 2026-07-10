import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'daos/account_repository.dart';
import 'daos/budget_repository.dart';
import 'daos/category_repository.dart';
import 'daos/recurring_rule_repository.dart';
import 'daos/savings_goal_repository.dart';
import 'daos/settings_repository.dart';
import 'daos/tag_repository.dart';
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
    Settings,
    SavingsGoals,
  ],
  daos: [
    CategoryRepository,
    AccountRepository,
    TransactionRepository,
    BudgetRepository,
    RecurringRuleRepository,
    SettingsRepository,
    SavingsGoalRepository,
    TagRepository,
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
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      if (seedOnCreate) {
        await seedDefaults(this);
      }
      await settingsRepository.ensureDefaultRow();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await m.createTable(settings);
        await settingsRepository.ensureDefaultRow();
      }
      if (from < 3) {
        await m.addColumn(settings, settings.budgetAlertsEnabled);
        await m.addColumn(settings, settings.billRemindersEnabled);
        await m.addColumn(settings, settings.billReminderLeadDays);
        await m.createTable(savingsGoals);
      }
    },
    beforeOpen: (details) async {
      // drift doesn't enable FK enforcement by default; the schema relies
      // on it for restrict/cascade/set-null behavior on delete.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Wipes all user data back to a fresh-install state: every transaction,
  /// budget and recurring rule is deleted, categories reset to the seeded
  /// defaults, and accounts (Cash/UPI/Card/Bank, plus anything the user
  /// added) are left untouched. Backs Settings > Data > "Erase all data".
  ///
  /// Runs in a single transaction so a failure partway through can't leave
  /// the data half-erased. Order matters: transactions and recurring rules
  /// both hold a restrict-on-delete FK to categories (see tables.dart), so
  /// they have to go before categories can be deleted.
  Future<void> eraseAllData() async {
    await transaction(() async {
      await delete(transactions).go();
      await delete(budgets).go();
      await delete(recurringRules).go();
      await delete(categories).go();
      await seedDefaultCategories(this);
    });
  }

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File(p.join(dbFolder.path, 'stax.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }
}
