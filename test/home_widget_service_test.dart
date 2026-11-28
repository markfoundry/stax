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
  late int foodId;
  late Directory support;

  setUp(() async {
    db = openTestDatabase(seed: true);
    pushed = {};
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      if (call.method == 'saveWidgetData') {
        pushed[args!['id']! as String] = args['data'];
      }
      return true;
    });
    support = Directory.systemTemp.createTempSync('stax_widget_');
    messenger.setMockMethodCallHandler(pathChannel, (call) async => support.path);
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

  test('widgetMonthStamp zero-pads the month', () {
    expect(widgetMonthStamp((year: 2026, month: 1)), '2026-01');
    expect(widgetMonthStamp((year: 2026, month: 11)), '2026-11');
  });

  test('every push carries the current calendar month stamp and label', () async {
    await sync();

    final month = currentMonthKey();
    expect(pushed['widget_month'], widgetMonthStamp(month));
    const names = [
      'January', 'February', 'March', 'April', 'May', 'June', 'July',
      'August', 'September', 'October', 'November', 'December',
    ];
    expect(pushed['widget_month_label'], names[month.month - 1]);
  });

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

  test('no overall budget pushes an empty budget total', () async {
    await spend(48000);

    await sync();

    expect(pushed['budget_total_text'], '');
  });

  test('the never-read income key is gone', () async {
    await sync();

    expect(pushed.containsKey('income_this_month_text'), isFalse);
  });
}
