import 'dart:convert';

import 'package:share_plus/share_plus.dart';

import '../data/local/daos/account_repository.dart';
import '../data/local/daos/budget_repository.dart';
import '../data/local/daos/category_repository.dart';
import '../data/local/daos/recurring_rule_repository.dart';
import '../data/local/daos/transaction_repository.dart';

/// Builds and shares a full JSON snapshot of every table (categories,
/// accounts, transactions, budgets, recurring rules). Backs Settings >
/// Data > "Backup & restore" > "Back up now" - a wider safety net than the
/// transactions-only CSV export, for reinstalling Stax itself rather than
/// migrating into another app.
class BackupService {
  const BackupService();

  /// Pure data assembly, no file IO - directly testable against an
  /// in-memory database.
  Future<Map<String, dynamic>> buildBackup({
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
    required BudgetRepository budgetRepository,
    required RecurringRuleRepository recurringRuleRepository,
  }) async {
    final categories = await categoryRepository.getAll();
    final accounts = await accountRepository.getAll();
    final transactions = await transactionRepository.getAll();
    final budgets = await budgetRepository.getAll();
    final recurringRules = await recurringRuleRepository.getAll();

    return {
      'app': 'stax',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'categories': [
        for (final c in categories)
          {
            'id': c.id,
            'name': c.name,
            'color': c.color,
            'icon': c.icon,
            'kind': c.kind.name,
            'sortOrder': c.sortOrder,
            'archived': c.archived,
          },
      ],
      'accounts': [
        for (final a in accounts)
          {
            'id': a.id,
            'name': a.name,
            'type': a.type,
            'color': a.color,
            'archived': a.archived,
          },
      ],
      'transactions': [
        for (final t in transactions)
          {
            'id': t.id,
            'amountPaise': t.amountPaise,
            'type': t.type.name,
            'categoryId': t.categoryId,
            'accountId': t.accountId,
            'payee': t.payee,
            'note': t.note,
            'occurredAt': t.occurredAt.toIso8601String(),
            'createdAt': t.createdAt.toIso8601String(),
            'updatedAt': t.updatedAt.toIso8601String(),
            'source': t.source.name,
          },
      ],
      'budgets': [
        for (final b in budgets)
          {
            'id': b.id,
            'categoryId': b.categoryId,
            'amountPaise': b.amountPaise,
            'periodType': b.periodType.name,
            'periodStart': b.periodStart.toIso8601String(),
            'createdAt': b.createdAt.toIso8601String(),
          },
      ],
      'recurringRules': [
        for (final r in recurringRules)
          {
            'id': r.id,
            'amountPaise': r.amountPaise,
            'type': r.type.name,
            'categoryId': r.categoryId,
            'accountId': r.accountId,
            'payee': r.payee,
            'note': r.note,
            'frequency': r.frequency.name,
            'interval': r.interval,
            'nextRunAt': r.nextRunAt.toIso8601String(),
            'endAt': r.endAt?.toIso8601String(),
            'active': r.active,
          },
      ],
    };
  }

  /// [buildBackup], pretty-printed to a JSON string.
  Future<String> buildBackupJson({
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
    required BudgetRepository budgetRepository,
    required RecurringRuleRepository recurringRuleRepository,
  }) async {
    final backup = await buildBackup(
      transactionRepository: transactionRepository,
      categoryRepository: categoryRepository,
      accountRepository: accountRepository,
      budgetRepository: budgetRepository,
      recurringRuleRepository: recurringRuleRepository,
    );
    return const JsonEncoder.withIndent('  ').convert(backup);
  }

  /// Shares [buildBackupJson]'s output via the native share sheet (or the
  /// Web Share API/download on web). Builds the [XFile] straight from bytes
  /// rather than writing a temp file first - works the same way on every
  /// platform share_plus supports, web included, since there's no
  /// filesystem to stage a temp file on there. Platform-channel call - not
  /// unit-tested, exercised manually.
  Future<void> shareBackup({
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
    required BudgetRepository budgetRepository,
    required RecurringRuleRepository recurringRuleRepository,
  }) async {
    final json = await buildBackupJson(
      transactionRepository: transactionRepository,
      categoryRepository: categoryRepository,
      accountRepository: accountRepository,
      budgetRepository: budgetRepository,
      recurringRuleRepository: recurringRuleRepository,
    );

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(json),
            name: 'stax_backup.json',
            mimeType: 'application/json',
          ),
        ],
        subject: 'Stax backup',
      ),
    );
  }
}
