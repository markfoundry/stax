import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/home_widget_service_io.dart';
import 'package:stax/state/transaction_providers.dart' show currentMonthKey;

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('home_widget');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  late AppDatabase db;
  late Map<String, Object?> pushed;
  late List<Map<Object?, Object?>> updates;
  late int foodId;
  late Directory support;

  setUp(() async {
    db = openTestDatabase(seed: true);
    pushed = {};
    updates = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      if (call.method == 'saveWidgetData') {
        pushed[args!['id']! as String] = args['data'];
      }
      if (call.method == 'updateWidget') updates.add(args!);
      return true;
    });
    support = Directory.systemTemp.createTempSync('stax_widget_');
    messenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => support.path,
    );
    final categories = await db.categoryRepository.getAll();
    foodId = categories.first.id;
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(pathChannel, null);
    support.deleteSync(recursive: true);
    await db.close();
  });

  Future<void> sync() => const HomeWidgetService().sync(
    transactionRepository: db.transactionRepository,
    budgetRepository: db.budgetRepository,
  );

  Future<void> spend(int paise) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: paise,
      type: TransactionType.expense,
      categoryId: foodId,
      occurredAt: DateTime.now(),
    ),
  );

  test('every widget is updated by its full class name', () async {
    await sync();

    // home_widget would otherwise build "<applicationId>.<name>", and the
    // provider classes live under the in.stax.stax namespace, not under the
    // Play application id.
    final names = [for (final u in updates) u['qualifiedAndroidName']];
    expect(names, hasLength(7));
    expect(
      names,
      containsAll([
        'in.stax.stax.ThisMonthWidgetProvider',
        'in.stax.stax.ThisMonthCompactWidgetProvider',
        'in.stax.stax.BudgetCompactWidgetProvider',
        'in.stax.stax.BudgetCompactSquareWidgetProvider',
        'in.stax.stax.QuickAddWidgetProvider',
        'in.stax.stax.SpendTrendWidgetProvider',
        'in.stax.stax.SpendTrendCompactWidgetProvider',
      ]),
    );
    expect(updates.every((u) => u['android'] == null), isTrue);
  });

  test('widgetMonthStamp zero-pads the month', () {
    expect(widgetMonthStamp((year: 2026, month: 1)), '2026-01');
    expect(widgetMonthStamp((year: 2026, month: 11)), '2026-11');
  });

  test(
    'every push carries the current calendar month stamp and label',
    () async {
      await sync();

      final month = currentMonthKey();
      expect(pushed['widget_month'], widgetMonthStamp(month));
      const names = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      expect(pushed['widget_month_label'], names[month.month - 1]);
    },
  );

  test('the budget total rides along for the stale state', () async {
    await spend(48000);
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        categoryId: const Value(null),
        amountPaise: 3000000,
        periodStart: DateTime(DateTime.now().year, DateTime.now().month),
      ),
    );

    await sync();

    expect(pushed['budget_total_text'], '₹30,000');
    expect(pushed['spent_this_month_text'], '₹480');
  });

  test(
    'an entry kept outside the budget leaves the ring, not the spent text',
    () async {
      // 2,250 counted + 5,000 outside, against a 6,000 budget: the total (7,250)
      // is over the budget, the counted spend (2,250) is not.
      await spend(225000);
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 500000,
          type: TransactionType.expense,
          categoryId: foodId,
          occurredAt: DateTime.now(),
          excludeFromBudget: const Value(true),
        ),
      );
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          categoryId: const Value(null),
          amountPaise: 600000,
          periodStart: DateTime(DateTime.now().year, DateTime.now().month),
        ),
      );

      await sync();

      expect(pushed['spent_this_month_text'], '₹7,250');
      expect(pushed['over_budget'], isFalse);
      expect(pushed['budget_progress_pct'], 38);
      expect(pushed['budget_percent_text'], '38%');
      expect(pushed['left_text'], '₹3,750 left');
    },
  );

  test('no overall budget pushes an empty budget total', () async {
    await spend(48000);

    await sync();

    expect(pushed['budget_total_text'], '');
  });

  test('the never-read income key is gone', () async {
    await sync();

    expect(pushed.containsKey('income_this_month_text'), isFalse);
  });

  group('quick add chips', () {
    Future<int> categoryId(String name) async =>
        (await db.categoryRepository.getAll())
            .firstWhere((c) => c.name == name)
            .id;

    Future<void> log(String category, {int daysAgo = 0, int times = 1}) async {
      final id = await categoryId(category);
      for (var i = 0; i < times; i++) {
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 1000,
            type: TransactionType.expense,
            categoryId: id,
            occurredAt: DateTime.now().subtract(Duration(days: daysAgo)),
          ),
        );
      }
    }

    test(
      'push id, name and color of the most-used categories, most first',
      () async {
        await log('Transport', times: 3);
        await log('Food & Dining', times: 2);

        await sync();

        expect(pushed['qa_count'], 2);
        expect(pushed['qa_cat_1_name'], 'Transport');
        expect(pushed['qa_cat_1_id'], await categoryId('Transport'));
        expect(pushed['qa_cat_2_name'], 'Food & Dining');
        expect(
          pushed['qa_cat_1_color'],
          matches(RegExp(r'^#[0-9A-Fa-f]{6,8}$')),
        );
      },
    );

    test('blank the unused slots so the widget hides them', () async {
      await log('Transport');

      await sync();

      expect(pushed['qa_count'], 1);
      expect(pushed['qa_cat_2_name'], '');
      expect(pushed['qa_cat_2_id'], 0);
      expect(pushed['qa_cat_3_color'], '');
    });

    test('ignore spend older than 30 days', () async {
      await log('Transport', daysAgo: 45, times: 5);

      await sync();

      expect(pushed['qa_count'], 0);
      expect(pushed['qa_cat_1_name'], '');
    });
  });
}
