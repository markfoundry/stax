import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/monthly_report_service.dart';
import 'package:stax/ui/utils/currency.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int foodId;
  late int transportId;
  late int incomeId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    transportId = categories.firstWhere((c) => c.name == 'Transport').id;
    incomeId = categories.firstWhere((c) => c.name == 'Income').id;
  });

  tearDown(() => db.close());

  Future<void> seedJuly() async {
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 40000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Swiggy'),
        occurredAt: DateTime(2026, 7, 2),
      ),
    );
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 20000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('Swiggy'),
        occurredAt: DateTime(2026, 7, 10),
      ),
    );
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 15000,
        type: TransactionType.expense,
        categoryId: transportId,
        payee: const Value('Uber'),
        occurredAt: DateTime(2026, 7, 5),
      ),
    );
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 500000,
        type: TransactionType.income,
        categoryId: incomeId,
        payee: const Value('Employer'),
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
    // A different month - must never leak into the July report.
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 99999,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: DateTime(2026, 6, 15),
      ),
    );

    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 100000,
        periodStart: DateTime(2026, 7),
      ),
    );
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: Value(foodId),
        amountPaise: 50000,
        periodStart: DateTime(2026, 7),
      ),
    );
  }

  Future<MonthlyReportData> buildJulyReport({
    bool includeTransactions = false,
  }) {
    return const MonthlyReportService().buildReportData(
      year: 2026,
      month: 7,
      transactionRepository: db.transactionRepository,
      budgetRepository: db.budgetRepository,
      categoryRepository: db.categoryRepository,
      currency: defaultCurrency,
      displayName: 'Priyanshu',
      includeTransactions: includeTransactions,
    );
  }

  test(
    'totals, net and category breakdown are scoped to the chosen month',
    () async {
      await seedJuly();
      final data = await buildJulyReport();

      expect(
        data.totalSpentPaise,
        75000,
      ); // 40000 + 20000 + 15000, June excluded
      expect(data.totalIncomePaise, 500000);
      expect(data.netPaise, 425000);

      expect(data.categoryBreakdown, hasLength(2));
      expect(data.categoryBreakdown[0].categoryName, 'Food & Dining');
      expect(data.categoryBreakdown[0].totalPaise, 60000);
      expect(data.categoryBreakdown[1].categoryName, 'Transport');
      expect(data.categoryBreakdown[1].totalPaise, 15000);
    },
  );

  test(
    'overall and per-category budgets split correctly with over-budget flagged',
    () async {
      await seedJuly();
      final data = await buildJulyReport();

      expect(data.overallBudget, isNotNull);
      expect(data.overallBudget!.spentPaise, 75000);
      expect(data.overallBudget!.isOverBudget, isFalse);

      expect(data.categoryBudgets, hasLength(1));
      final foodBudget = data.categoryBudgets.single;
      expect(foodBudget.categoryName, 'Food & Dining');
      expect(foodBudget.spentPaise, 60000);
      expect(foodBudget.budgetedPaise, 50000);
      expect(foodBudget.isOverBudget, isTrue);
    },
  );

  test('top payees aggregate expense-only spend, biggest first', () async {
    await seedJuly();
    final data = await buildJulyReport();

    expect(data.topPayees, hasLength(2));
    expect(data.topPayees[0].payee, 'Swiggy');
    expect(data.topPayees[0].totalPaise, 60000); // 40000 + 20000, combined
    expect(data.topPayees[1].payee, 'Uber');
    expect(data.topPayees[1].totalPaise, 15000);
    // Employer is only on the income transaction, so it never counts.
    expect(data.topPayees.any((p) => p.payee == 'Employer'), isFalse);
  });

  test(
    'six-month trend ends at the report month and matches its total spend',
    () async {
      await seedJuly();
      final data = await buildJulyReport();

      expect(data.sixMonthTrend, hasLength(6));
      final july = data.sixMonthTrend.last;
      expect(july.year, 2026);
      expect(july.month, 7);
      expect(july.totalPaise, data.totalSpentPaise);
    },
  );

  test(
    'transactions are empty by default and populated (with category names) when asked',
    () async {
      await seedJuly();

      final withoutLedger = await buildJulyReport();
      expect(withoutLedger.transactions, isEmpty);

      final withLedger = await buildJulyReport(includeTransactions: true);
      expect(withLedger.transactions, hasLength(4)); // July only, June excluded
      final swiggyRow = withLedger.transactions.firstWhere(
        (t) => t.payee == 'Swiggy',
      );
      expect(swiggyRow.categoryName, 'Food & Dining');
      expect(swiggyRow.type, TransactionType.expense);
    },
  );

  test('an empty month reports all-zero without throwing', () async {
    final data = await buildJulyReport();

    expect(data.totalSpentPaise, 0);
    expect(data.totalIncomePaise, 0);
    expect(data.netPaise, 0);
    expect(data.categoryBreakdown, isEmpty);
    expect(data.overallBudget, isNull);
    expect(data.categoryBudgets, isEmpty);
    expect(data.topPayees, isEmpty);
    expect(data.sixMonthTrend, hasLength(6));
    expect(data.transactions, isEmpty);
  });
}
