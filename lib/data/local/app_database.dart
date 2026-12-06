import 'package:drift/drift.dart';

import 'connection/connection.dart' as connection;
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
    PendingCaptures,
    MerchantRules,
    CaptureAccountLinks,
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
    : super(executor ?? connection.connect());

  final bool seedOnCreate;

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      if (seedOnCreate) {
        await seedDefaults(this);
      }
      await settingsRepository.ensureDefaultRow();
    },
    // Every step is safe to run on a table that already has what it adds.
    // Tables are created in today's shape (createTable is IF NOT EXISTS), so
    // a later "add column" step can find its column already there: a v1
    // install used to die with "duplicate column name" because the v2 step
    // created settings complete and the v3 step then added to it. The same
    // guard covers an upgrade that was interrupted part-way.
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await m.createTable(settings);
        await settingsRepository.ensureDefaultRow();
      }
      if (from < 3) {
        await _addColumnIfMissing(m, settings, settings.budgetAlertsEnabled);
        await _addColumnIfMissing(m, settings, settings.billRemindersEnabled);
        await _addColumnIfMissing(m, settings, settings.billReminderLeadDays);
        await m.createTable(savingsGoals);
      }
      if (from < 4) {
        await _addColumnIfMissing(m, recurringRules, recurringRules.anchorDay);
        // Backfill each existing rule's anchor from the day it currently
        // runs on, so a pre-existing "31st" rule keeps returning to the
        // 31st instead of ratcheting down the first time it hits a short
        // month. Done in Dart rather than SQL so the day is read in local
        // time, matching how every other date in the app is interpreted.
        await _backfillRecurringAnchorDays();
      }
      if (from < 5) {
        await _addColumnIfMissing(m, settings, settings.smsCaptureEnabled);
        await _addColumnIfMissing(m, settings, settings.smsHistoryImportedAt);
        await m.createTable(pendingCaptures);
        await m.createTable(merchantRules);
        await m.createTable(captureAccountLinks);
      }
      if (from < 6) {
        await _addColumnIfMissing(m, settings, settings.calculatorPad);
      }
      if (from < 7) {
        // Existing entries all count toward the budget, as before.
        await _addColumnIfMissing(
          m,
          transactions,
          transactions.excludeFromBudget,
        );
      }
      if (from < 8) {
        // Month and range reads on a long history were a full scan and sort.
        await customStatement(
          'CREATE INDEX IF NOT EXISTS transactions_occurred_at '
          'ON transactions (occurred_at)',
        );
      }
    },
    beforeOpen: (details) async {
      // drift doesn't enable FK enforcement by default; the schema relies
      // on it for restrict/cascade/set-null behavior on delete.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// `ALTER TABLE ... ADD COLUMN` only when [table] does not have [column]
  /// yet. SQLite has no "ADD COLUMN IF NOT EXISTS".
  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo<Table, dynamic> table,
    GeneratedColumn<Object> column,
  ) async {
    final existing = await customSelect(
      'PRAGMA table_info("${table.actualTableName}")',
    ).get();
    if (existing.any((row) => row.read<String>('name') == column.name)) return;
    await m.addColumn(table, column);
  }

  /// Sets `anchorDay` on every rule that predates the column, from the day
  /// its `nextRunAt` currently falls on. See the column's own doc comment
  /// in tables.dart for why the anchor can't be derived at advance time.
  Future<void> _backfillRecurringAnchorDays() async {
    final rules = await select(recurringRules).get();
    for (final rule in rules) {
      if (rule.anchorDay != null) continue;
      await (update(recurringRules)..where((r) => r.id.equals(rule.id))).write(
        RecurringRulesCompanion(anchorDay: Value(rule.nextRunAt.day)),
      );
    }
  }

  /// Wipes all user data back to a fresh-install state: every transaction,
  /// budget, recurring rule and SMS capture (raw text, merchant rules and
  /// account links included) is deleted, categories reset to the seeded
  /// defaults, and accounts (Cash/UPI/Card/Bank, plus anything the user
  /// added) are left untouched. Backs Settings > Data > "Erase all data".
  ///
  /// Runs in a single transaction so a failure partway through can't leave
  /// the data half-erased. Order matters: transactions and recurring rules
  /// both hold a restrict-on-delete FK to categories (see tables.dart), so
  /// they have to go before categories can be deleted.
  Future<void> eraseAllData() async {
    await transaction(() async {
      await delete(pendingCaptures).go();
      await delete(merchantRules).go();
      await delete(captureAccountLinks).go();
      await delete(transactions).go();
      await delete(budgets).go();
      await delete(recurringRules).go();
      await delete(categories).go();
      await seedDefaultCategories(this);
    });
  }
}
