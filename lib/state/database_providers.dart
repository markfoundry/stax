import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/account_repository.dart';
import 'package:stax/data/local/daos/budget_repository.dart';
import 'package:stax/data/local/daos/category_repository.dart';
import 'package:stax/data/local/daos/recurring_rule_repository.dart';
import 'package:stax/data/local/daos/savings_goal_repository.dart';
import 'package:stax/data/local/daos/settings_repository.dart';
import 'package:stax/data/local/daos/tag_repository.dart';
import 'package:stax/data/local/daos/transaction_repository.dart';

/// The app's single [AppDatabase] instance.
///
/// main() creates (and dev-seeds) the database before `runApp`, then
/// overrides this provider with that exact instance via
/// `databaseProvider.overrideWithValue(db)` so the whole provider tree
/// shares one connection. Tests do the same with an in-memory database
/// (see test/widget_test.dart). The body below should never actually run.
final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError(
    'databaseProvider has no default - override it with a real AppDatabase '
    'in main() (production) or a test database (tests).',
  );
});

final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => ref.watch(databaseProvider).categoryRepository,
);

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => ref.watch(databaseProvider).accountRepository,
);

final transactionRepositoryProvider = Provider<TransactionRepository>(
  (ref) => ref.watch(databaseProvider).transactionRepository,
);

final budgetRepositoryProvider = Provider<BudgetRepository>(
  (ref) => ref.watch(databaseProvider).budgetRepository,
);

final recurringRuleRepositoryProvider = Provider<RecurringRuleRepository>(
  (ref) => ref.watch(databaseProvider).recurringRuleRepository,
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => ref.watch(databaseProvider).settingsRepository,
);

final savingsGoalRepositoryProvider = Provider<SavingsGoalRepository>(
  (ref) => ref.watch(databaseProvider).savingsGoalRepository,
);

final tagRepositoryProvider = Provider<TagRepository>(
  (ref) => ref.watch(databaseProvider).tagRepository,
);
