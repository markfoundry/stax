import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/subscription_detector.dart';
import 'package:stax/services/subscription_rules.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/subscription_providers.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = openTestDatabase();
    categoryId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Entertainment',
        color: '#FF7043',
        icon: 'movie',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() => db.close());

  Future<void> addExpense(
    DateTime on, {
    String? payee = 'Netflix',
    int amount = 64900,
    TransactionType type = TransactionType.expense,
  }) async {
    await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: amount,
        type: type,
        categoryId: categoryId,
        payee: Value(payee),
        occurredAt: on,
      ),
    );
  }

  /// Four monthly charges ending last month, on a day every month has.
  Future<void> addMonthlyHistory({String payee = 'Netflix'}) async {
    final now = DateTime.now();
    for (var back = 4; back >= 1; back--) {
      await addExpense(
        DateTime(now.year, now.month - back, 20, 9),
        payee: payee,
      );
    }
  }

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<T> until<T>(
    ProviderContainer container,
    T Function() read,
    bool Function(T) ready,
  ) async {
    for (var i = 0; i < 200; i++) {
      final value = read();
      if (ready(value)) return value;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return read();
  }

  group('TransactionRepository.watchExpensesSince', () {
    test(
      'returns only expenses on or after the cutoff, oldest first',
      () async {
        await addExpense(DateTime(2026, 5, 31, 23), payee: 'before');
        await addExpense(DateTime(2026, 7, 1), payee: 'second');
        await addExpense(DateTime(2026, 6, 1), payee: 'first');
        await addExpense(
          DateTime(2026, 6, 15),
          payee: 'salary',
          type: TransactionType.income,
        );

        final rows = await db.transactionRepository
            .watchExpensesSince(DateTime(2026, 6, 1))
            .first;

        expect(rows.map((t) => t.payee), ['first', 'second']);
      },
    );
  });

  group('addSubscriptionAsRecurring', () {
    SubscriptionCandidate candidate({
      required DateTime next,
      required int anchor,
    }) => SubscriptionCandidate(
      key: 'payee:cloud storage',
      payee: 'Cloud Storage',
      note: null,
      amountPaise: 19900,
      categoryId: categoryId,
      accountId: null,
      cadence: SubscriptionCadence.monthly,
      occurrences: 4,
      lastDate: DateTime(2027, 1, 31),
      nextExpectedDate: next,
      anchorDay: anchor,
      confidence: 0.9,
    );

    test('creates a monthly rule from the candidate', () async {
      final accountId = await db.accountRepository.create(
        AccountsCompanion.insert(name: 'UPI', type: 'upi', color: '#00AA00'),
      );
      final c = SubscriptionCandidate(
        key: 'payee:netflix',
        payee: 'Netflix',
        note: null,
        amountPaise: 64900,
        categoryId: categoryId,
        accountId: accountId,
        cadence: SubscriptionCadence.monthly,
        occurrences: 4,
        lastDate: DateTime(2026, 11, 5),
        nextExpectedDate: DateTime(2026, 12, 5),
        anchorDay: 5,
        confidence: 0.9,
      );

      final id = await addSubscriptionAsRecurring(
        db.recurringRuleRepository,
        c,
      );

      final rule = (await db.recurringRuleRepository.getById(id))!;
      expect(rule.amountPaise, 64900);
      expect(rule.type, TransactionType.expense);
      expect(rule.categoryId, categoryId);
      expect(rule.accountId, accountId);
      expect(rule.payee, 'Netflix');
      expect(rule.frequency, RecurringFrequency.monthly);
      expect(rule.interval, 1);
      expect(rule.nextRunAt, DateTime(2026, 12, 5));
      expect(rule.anchorDay, 5);
      expect(rule.active, isTrue);
    });

    test('keeps the 31st anchor when next lands on a clamped Feb 28', () async {
      final id = await addSubscriptionAsRecurring(
        db.recurringRuleRepository,
        candidate(next: DateTime(2027, 2, 28), anchor: 31),
      );

      final rule = (await db.recurringRuleRepository.getById(id))!;
      expect(rule.nextRunAt, DateTime(2027, 2, 28));
      expect(rule.anchorDay, 31);

      final created = await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2027, 2, 28, 12),
      );
      expect(created, hasLength(1));
      final after = (await db.recurringRuleRepository.getById(id))!;
      expect(after.nextRunAt, DateTime(2027, 3, 31));
    });

    test('never posts the charge that is already logged', () async {
      final id = await addSubscriptionAsRecurring(
        db.recurringRuleRepository,
        candidate(next: DateTime(2027, 2, 28), anchor: 31),
      );

      final created = await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2027, 2, 5),
      );

      expect(created, isEmpty);
      expect(await db.transactionRepository.getAll(), isEmpty);
      expect(
        (await db.recurringRuleRepository.getById(id))!.nextRunAt,
        DateTime(2027, 2, 28),
      );
    });
  });

  group('SubscriptionPrefs', () {
    test('the home row stays hidden for 14 days, then returns', () {
      final at = DateTime(2026, 11, 1, 10);
      final prefs = SubscriptionPrefs(homeRowDismissedAt: at);

      expect(prefs.homeRowHiddenAt(DateTime(2026, 11, 1, 10, 5)), isTrue);
      expect(prefs.homeRowHiddenAt(DateTime(2026, 11, 14, 23)), isTrue);
      expect(prefs.homeRowHiddenAt(DateTime(2026, 11, 15, 10)), isFalse);
      expect(
        const SubscriptionPrefs().homeRowHiddenAt(DateTime(2026, 11, 1)),
        isFalse,
      );
    });
  });

  group('subscriptionPrefsProvider', () {
    test('a dismissal survives a restart', () async {
      final first = makeContainer();
      await first.read(subscriptionPrefsProvider.future);
      await first
          .read(subscriptionPrefsProvider.notifier)
          .dismiss('payee:netflix');

      final second = makeContainer();
      final reloaded = await second.read(subscriptionPrefsProvider.future);

      expect(reloaded.dismissed, {'payee:netflix'});
      final stored = await SharedPreferences.getInstance();
      expect(stored.getStringList(SubscriptionPrefsNotifier.dismissedKey), [
        'payee:netflix',
      ]);
    });

    test('restore removes a dismissal for good', () async {
      final first = makeContainer();
      await first.read(subscriptionPrefsProvider.future);
      final notifier = first.read(subscriptionPrefsProvider.notifier);
      await notifier.dismiss('payee:netflix');
      await notifier.dismiss('payee:spotify');
      await notifier.restore('payee:netflix');

      final reloaded = await makeContainer().read(
        subscriptionPrefsProvider.future,
      );

      expect(reloaded.dismissed, {'payee:spotify'});
    });

    test('hiding the home row survives a restart', () async {
      final first = makeContainer();
      await first.read(subscriptionPrefsProvider.future);
      final at = DateTime(2026, 11, 20, 9, 30);
      await first.read(subscriptionPrefsProvider.notifier).hideHomeRow(at);

      final reloaded = await makeContainer().read(
        subscriptionPrefsProvider.future,
      );

      expect(reloaded.homeRowDismissedAt, at);
      expect(reloaded.homeRowHiddenAt(at.add(const Duration(days: 3))), isTrue);
    });

    test(
      'falls back to defaults when the stored values are unreadable',
      () async {
        SharedPreferences.setMockInitialValues({
          SubscriptionPrefsNotifier.dismissedKey: 'not a list',
        });
        SharedPreferences.resetStatic();

        final prefs = await makeContainer().read(
          subscriptionPrefsProvider.future,
        );

        expect(prefs.dismissed, isEmpty);
        expect(prefs.homeRowDismissedAt, isNull);
      },
    );
  });

  group('subscriptionCandidatesProvider', () {
    test('suggests a monthly payee from history', () async {
      await addMonthlyHistory();
      final container = makeContainer();
      container.listen(subscriptionCandidatesProvider, (_, _) {});

      final found = await until(
        container,
        () => container.read(subscriptionCandidatesProvider),
        (v) => v.isNotEmpty,
      );

      expect(found.map((c) => c.key), ['payee:netflix']);
    });

    test('drops it once dismissed', () async {
      await addMonthlyHistory();
      final container = makeContainer();
      container.listen(subscriptionCandidatesProvider, (_, _) {});
      await until(
        container,
        () => container.read(subscriptionCandidatesProvider),
        (v) => v.isNotEmpty,
      );

      await container
          .read(subscriptionPrefsProvider.notifier)
          .dismiss('payee:netflix');

      expect(container.read(subscriptionCandidatesProvider), isEmpty);
    });

    test('drops it once a recurring rule covers it', () async {
      await addMonthlyHistory();
      final container = makeContainer();
      container.listen(subscriptionCandidatesProvider, (_, _) {});
      final found = await until(
        container,
        () => container.read(subscriptionCandidatesProvider),
        (v) => v.isNotEmpty,
      );

      await addSubscriptionAsRecurring(
        db.recurringRuleRepository,
        found.single,
      );

      final after = await until(
        container,
        () => container.read(subscriptionCandidatesProvider),
        (v) => v.isEmpty,
      );
      expect(after, isEmpty);
    });
  });
}
