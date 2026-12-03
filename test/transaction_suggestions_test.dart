// The Add screen's pre-fill lookups: the last used category per type and the
// payee history, plus the ranking that narrows it as the user types.

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/transaction_suggestions.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/state/add_suggestion_providers.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late Map<String, int> ids;
  late int cashId;
  late int upiId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    ids = {for (final c in await db.categoryRepository.getAll()) c.name: c.id};
    final accounts = await db.accountRepository.getAll();
    cashId = accounts[0].id;
    upiId = accounts[1].id;
  });

  tearDown(() => db.close());

  Future<int> add(
    String category, {
    required DateTime at,
    TransactionType type = TransactionType.expense,
    String? payee,
    int? accountId,
    int? recurringRuleId,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 10000,
      type: type,
      categoryId: ids[category]!,
      accountId: Value(accountId),
      payee: Value(payee),
      occurredAt: at,
      recurringRuleId: Value(recurringRuleId),
    ),
  );

  final day = DateTime(2026, 7, 10, 12);

  group('lastUsedCategoryId', () {
    test('is null with no history', () async {
      expect(
        await db.transactionRepository.lastUsedCategoryId(
          TransactionType.expense,
        ),
        isNull,
      );
    });

    test('is the category of the newest transaction of that type', () async {
      await add('Food & Dining', at: day);
      await add('Transport', at: day.add(const Duration(days: 2)));
      await add('Bills', at: day.add(const Duration(days: 1)));
      await add(
        'Income',
        at: day.add(const Duration(days: 9)),
        type: TransactionType.income,
      );

      final repo = db.transactionRepository;
      expect(
        await repo.lastUsedCategoryId(TransactionType.expense),
        ids['Transport'],
      );
      expect(
        await repo.lastUsedCategoryId(TransactionType.income),
        ids['Income'],
      );
    });

    test('the later row wins when two happened at the same moment', () async {
      await add('Food & Dining', at: day);
      await add('Bills', at: day);
      expect(
        await db.transactionRepository.lastUsedCategoryId(
          TransactionType.expense,
        ),
        ids['Bills'],
      );
    });

    test('skips an archived category', () async {
      await add('Food & Dining', at: day);
      await add('Transport', at: day.add(const Duration(days: 1)));
      await db.categoryRepository.updateCategory(
        ids['Transport']!,
        const CategoriesCompanion(archived: Value(true)),
      );
      expect(
        await db.transactionRepository.lastUsedCategoryId(
          TransactionType.expense,
        ),
        ids['Food & Dining'],
      );
    });

    test('skips entries a recurring rule posted', () async {
      final ruleId = await db.recurringRuleRepository.create(
        RecurringRulesCompanion.insert(
          amountPaise: 150000,
          type: TransactionType.expense,
          categoryId: ids['Bills']!,
          frequency: RecurringFrequency.monthly,
          nextRunAt: DateTime(2026, 8, 1),
        ),
      );
      await add('Food & Dining', at: day);
      await add(
        'Bills',
        at: day.add(const Duration(days: 5)),
        recurringRuleId: ruleId,
      );
      expect(
        await db.transactionRepository.lastUsedCategoryId(
          TransactionType.expense,
        ),
        ids['Food & Dining'],
      );
    });
  });

  group('payeeHistory', () {
    test('is empty with no payees', () async {
      await add('Bills', at: day);
      await add('Bills', at: day, payee: '   ');
      expect(
        await db.transactionRepository.payeeHistory(TransactionType.expense),
        isEmpty,
      );
    });

    test(
      'lists distinct payees newest first, ignoring case and spaces',
      () async {
        await add('Food & Dining', at: day, payee: 'Swiggy');
        await add(
          'Transport',
          at: day.add(const Duration(days: 1)),
          payee: 'Uber',
        );
        await add(
          'Food & Dining',
          at: day.add(const Duration(days: 2)),
          payee: ' swiggy ',
        );
        await add(
          'Food & Dining',
          at: day.add(const Duration(days: 3)),
          payee: 'SWIGGY',
        );

        final history = await db.transactionRepository.payeeHistory(
          TransactionType.expense,
        );
        expect(history.map((p) => p.payee), ['SWIGGY', 'Uber']);
        expect(history.map((p) => p.uses), [3, 1]);
      },
    );

    test(
      'carries the category and account of the newest transaction',
      () async {
        await add('Food & Dining', at: day, payee: 'Swiggy', accountId: cashId);
        await add(
          'Shopping',
          at: day.add(const Duration(days: 4)),
          payee: 'Swiggy',
          accountId: upiId,
        );
        await add(
          'Bills',
          at: day.add(const Duration(days: 2)),
          payee: 'Swiggy',
        );

        final swiggy = (await db.transactionRepository.payeeHistory(
          TransactionType.expense,
        )).single;
        expect(swiggy.uses, 3);
        expect(swiggy.categoryId, ids['Shopping']);
        expect(swiggy.accountId, upiId);
        expect(swiggy.lastUsedAt, day.add(const Duration(days: 4)));
      },
    );

    test('keeps expense and income payees apart', () async {
      await add('Food & Dining', at: day, payee: 'Swiggy');
      await add(
        'Income',
        at: day,
        payee: 'Acme Ltd',
        type: TransactionType.income,
      );

      final repo = db.transactionRepository;
      expect(
        (await repo.payeeHistory(TransactionType.expense)).map((p) => p.payee),
        ['Swiggy'],
      );
      expect(
        (await repo.payeeHistory(TransactionType.income)).map((p) => p.payee),
        ['Acme Ltd'],
      );
    });

    test('reads only the newest scanLimit rows', () async {
      await add('Bills', at: day, payee: 'Old');
      await add('Bills', at: day.add(const Duration(days: 1)), payee: 'New');
      final history = await db.transactionRepository.payeeHistory(
        TransactionType.expense,
        scanLimit: 1,
      );
      expect(history.map((p) => p.payee), ['New']);
    });
  });

  group('suggestPayees', () {
    PayeeUse use(String payee, int uses, int daysAgo) => PayeeUse(
      payee: payee,
      uses: uses,
      lastUsedAt: day.subtract(Duration(days: daysAgo)),
      categoryId: 1,
      accountId: null,
    );

    List<String> names(List<PayeeUse> list) => [for (final u in list) u.payee];

    // Newest first, as payeeHistory returns it.
    final history = [
      use('Uber', 1, 0),
      use('Zomato', 2, 1),
      use('Swiggy', 9, 2),
      use('Netflix', 4, 3),
      use('Metro', 6, 4),
      use('Chai Point', 1, 5),
      use('Gym', 3, 6),
      use('Pharmacy', 1, 7),
    ];

    test('with nothing typed it alternates newest and most used', () {
      expect(names(suggestPayees(history, '')), [
        'Uber', // newest
        'Swiggy', // most used
        'Zomato', // second newest
        'Metro', // second most used
        'Netflix', // third most used (the third newest, Swiggy, is shown)
        'Gym', // fourth most used
      ]);
    });

    test('caps the list and lists each payee once', () {
      final shown = suggestPayees(history, '');
      expect(shown, hasLength(6));
      expect(names(shown).toSet(), hasLength(6));
      expect(suggestPayees(history, '', limit: 3), hasLength(3));
      expect(suggestPayees(history.take(2).toList(), ''), hasLength(2));
    });

    test('filters by what is typed, ignoring case', () {
      expect(names(suggestPayees(history, 'SW')), ['Swiggy']);
      expect(names(suggestPayees(history, ' zom ')), ['Zomato']);
      expect(suggestPayees(history, 'nope'), isEmpty);
    });

    test(
      'payees starting with the text come before ones that merely contain it',
      () {
        final list = [
          use('Big Chai', 9, 0), // contains "chai", newest and most used
          use('Chai Point', 1, 1), // starts with it
          use('Chaiwala', 2, 2), // starts with it
        ];
        expect(names(suggestPayees(list, 'chai')), [
          'Chai Point',
          'Chaiwala',
          'Big Chai',
        ]);
      },
    );

    test('an empty history gives nothing', () {
      expect(suggestPayees(const [], ''), isEmpty);
      expect(suggestPayees(const [], 'a'), isEmpty);
    });
  });
}
