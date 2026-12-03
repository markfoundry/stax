import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup_service.dart';

const smsMarker = 'RAWSMSMARKER9c1d';

/// Every row of every table a backup covers, in a comparable shape.
Future<Map<String, List<Object?>>> dumpTables(AppDatabase db) async {
  // Unordered selects, so sort for a stable comparison.
  Future<List<Object?>> rows(TableInfo table) async =>
      (await db.select(table).get()).cast<Object?>()
        ..sort((a, b) => a.toString().compareTo(b.toString()));
  return {
    'categories': await rows(db.categories),
    'accounts': await rows(db.accounts),
    'transactions': await rows(db.transactions),
    'tags': await rows(db.tags),
    'transactionTags': await rows(db.transactionTags),
    'budgets': await rows(db.budgets),
    'recurringRules': await rows(db.recurringRules),
    'savingsGoals': await rows(db.savingsGoals),
    'merchantRules': await rows(db.merchantRules),
    'captureAccountLinks': await rows(db.captureAccountLinks),
    'pendingCaptures': await rows(db.pendingCaptures),
    'settings': await rows(db.settings),
  };
}

/// Fills every backed-up table with varied data (and the capture queue with
/// raw SMS text that must never leave the phone). Assumes a seeded db.
Future<void> populate(AppDatabase db) async {
  final categories = await db.categoryRepository.getAll();
  int cat(String name) => categories.firstWhere((c) => c.name == name).id;
  final accounts = await db.accountRepository.getAll();
  int acc(String name) => accounts.firstWhere((a) => a.name == name).id;

  final custom = await db.categoryRepository.create(
    CategoriesCompanion.insert(
      name: 'Pets',
      color: '#8D6E63',
      icon: 'pets',
      kind: CategoryKind.both,
      sortOrder: const Value(40),
      archived: const Value(true),
    ),
  );
  final wallet = await db.accountRepository.create(
    AccountsCompanion.insert(
      name: 'Old wallet',
      type: 'wallet',
      color: '#FFB300',
      archived: const Value(true),
    ),
  );

  final rent = await db.recurringRuleRepository.create(
    RecurringRulesCompanion.insert(
      amountPaise: 1500000,
      type: TransactionType.expense,
      categoryId: cat('Bills'),
      accountId: Value(acc('Bank')),
      payee: const Value('Landlord'),
      note: const Value('rent'),
      frequency: RecurringFrequency.monthly,
      interval: const Value(1),
      nextRunAt: DateTime(2026, 12, 31, 9),
      anchorDay: const Value(31),
      endAt: Value(DateTime(2027, 12, 31)),
    ),
  );
  await db.recurringRuleRepository.create(
    RecurringRulesCompanion.insert(
      amountPaise: 20000,
      type: TransactionType.income,
      categoryId: cat('Income'),
      frequency: RecurringFrequency.weekly,
      interval: const Value(2),
      nextRunAt: DateTime(2026, 12, 4, 7, 30),
      active: const Value(false),
    ),
  );

  final first = await db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 48000,
      type: TransactionType.expense,
      categoryId: cat('Food & Dining'),
      accountId: Value(acc('UPI')),
      payee: const Value('Swiggy'),
      note: const Value('dinner, "quoted" ₹ and newline\nok'),
      occurredAt: DateTime(2026, 11, 8, 21, 40),
      source: const Value(TransactionSource.sms),
    ),
  );
  final second = await db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 6500000,
      type: TransactionType.income,
      categoryId: cat('Income'),
      accountId: Value(acc('Bank')),
      payee: const Value('Salary'),
      occurredAt: DateTime(2026, 11, 1, 9),
      source: const Value(TransactionSource.manual),
    ),
  );
  await db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 99,
      type: TransactionType.expense,
      categoryId: custom,
      accountId: Value(wallet),
      occurredAt: DateTime(2025, 2, 28, 23, 59),
      source: const Value(TransactionSource.scan),
      receiptPath: const Value('/data/user/0/app/receipts/r1.jpg'),
    ),
  );
  await db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 1500000,
      type: TransactionType.expense,
      categoryId: cat('Bills'),
      occurredAt: DateTime(2026, 10, 31, 9),
      source: const Value(TransactionSource.share),
      recurringRuleId: Value(rent),
    ),
  );

  final work = await db.tagRepository.create(
    TagsCompanion.insert(name: 'Work', color: '#42A5F5'),
  );
  final trip = await db.tagRepository.create(
    TagsCompanion.insert(name: 'Trip', color: '#AB47BC'),
  );
  await db.tagRepository.setTagsForTransaction(first, [work, trip]);
  await db.tagRepository.setTagsForTransaction(second, [work]);

  await db.budgetRepository.create(
    BudgetsCompanion.insert(
      amountPaise: 6000000,
      periodStart: DateTime(2026, 11),
    ),
  );
  await db.budgetRepository.create(
    BudgetsCompanion.insert(
      categoryId: Value(cat('Food & Dining')),
      amountPaise: 1000000,
      periodStart: DateTime(2026, 11),
    ),
  );

  await db.savingsGoalRepository.create(
    SavingsGoalsCompanion.insert(
      name: 'Laptop',
      targetPaise: 9000000,
      savedPaise: const Value(2500000),
      deadline: Value(DateTime(2027, 3, 1)),
      color: '#66BB6A',
      icon: 'laptop',
    ),
  );
  await db.savingsGoalRepository.create(
    SavingsGoalsCompanion.insert(
      name: 'Trip fund',
      targetPaise: 100000,
      color: '#FF7043',
      icon: 'flight',
    ),
  );

  await db
      .into(db.merchantRules)
      .insert(
        MerchantRulesCompanion.insert(
          merchantKey: 'swiggy',
          kind: MerchantRuleKind.category,
          categoryId: Value(cat('Food & Dining')),
          autoAdd: const Value(true),
          trustedSender: const Value('AX-HDFCBK'),
          maxConfirmedPaise: const Value(90000),
        ),
      );
  await db
      .into(db.merchantRules)
      .insert(
        MerchantRulesCompanion.insert(
          merchantKey: 'promo.sender',
          kind: MerchantRuleKind.ignore,
        ),
      );
  await db
      .into(db.captureAccountLinks)
      .insert(
        CaptureAccountLinksCompanion.insert(
          last4: '1234',
          accountId: acc('UPI'),
        ),
      );
  await db
      .into(db.pendingCaptures)
      .insert(
        PendingCapturesCompanion.insert(
          fingerprint: 'fp-1',
          status: CaptureStatus.pending,
          rawText: const Value('Rs 480 debited. Ref $smsMarker'),
          sender: 'AX-HDFCBK',
          amountPaise: 48000,
          type: TransactionType.expense,
          occurredAt: DateTime(2026, 11, 8, 21, 40),
        ),
      );

  await db.settingsRepository.updateSettings(
    const SettingsCompanion(
      displayName: Value('Priya "P" Singh'),
      currencyCode: Value('USD'),
      monthStartDay: Value(5),
      themeMode: Value('light'),
      onboardingComplete: Value(true),
      budgetAlertsEnabled: Value(false),
      billRemindersEnabled: Value(true),
      billReminderLeadDays: Value(3),
      calculatorPad: Value(false),
      smsCaptureEnabled: Value(true),
    ),
  );
}

Future<Uint8List> backupBytes(AppDatabase db, {DateTime? now}) async =>
    Uint8List.fromList(
      utf8.encode(
        await const BackupService().buildBackupJson(database: db, now: now),
      ),
    );
