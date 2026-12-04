import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/subscription_detector.dart';

const _food = 1;
const _fun = 2;

int _nextId = 0;

Transaction tx(
  DateTime on, {
  String? payee,
  String? note,
  int amount = 64900,
  int category = _fun,
  int? account,
  TransactionType type = TransactionType.expense,
  int? ruleId,
}) {
  _nextId++;
  return Transaction(
    id: _nextId,
    amountPaise: amount,
    type: type,
    categoryId: category,
    accountId: account,
    payee: payee,
    note: note,
    occurredAt: on,
    createdAt: on,
    updatedAt: on,
    source: TransactionSource.manual,
    recurringRuleId: ruleId,
    excludeFromBudget: false,
  );
}

RecurringRule rule({
  String? payee,
  String? note,
  int amount = 64900,
  int category = _fun,
  bool active = true,
  TransactionType type = TransactionType.expense,
}) {
  return RecurringRule(
    id: ++_nextId,
    amountPaise: amount,
    type: type,
    categoryId: category,
    payee: payee,
    note: note,
    frequency: RecurringFrequency.monthly,
    interval: 1,
    nextRunAt: DateTime(2027, 1, 1),
    active: active,
  );
}

/// One charge on [day] of each of [months] (month index from [start]).
List<Transaction> monthly(
  DateTime start,
  int count, {
  String? payee = 'Netflix',
  String? note,
  int amount = 64900,
  int category = _fun,
  int? account,
}) {
  return [
    for (var i = 0; i < count; i++)
      tx(
        DateTime(start.year, start.month + i, start.day, 10),
        payee: payee,
        note: note,
        amount: amount,
        category: category,
        account: account,
      ),
  ];
}

List<SubscriptionCandidate> detect(
  List<Transaction> txns, {
  required DateTime now,
  List<RecurringRule> rules = const [],
  Set<String> dismissed = const {},
}) => const SubscriptionDetector().detect(
  transactions: txns,
  rules: rules,
  dismissed: dismissed,
  now: now,
);

void main() {
  group('normalizeSubscriptionName', () {
    test('strips references, domains and rails but keeps the words', () {
      expect(normalizeSubscriptionName('NETFLIX.COM 12345'), 'netflix');
      expect(normalizeSubscriptionName('Netflix #99887'), 'netflix');
      expect(normalizeSubscriptionName('UPI-NETFLIX-402938475'), 'netflix');
      expect(normalizeSubscriptionName('Spotify P1A2B3C'), 'spotify');
      expect(normalizeSubscriptionName('Hotstar2024'), 'hotstar');
      expect(normalizeSubscriptionName('  Jio   Fiber '), 'jio fiber');
      expect(normalizeSubscriptionName('Disney+ Hotstar'), 'disney hotstar');
    });

    test('empty for null, blank or all noise', () {
      expect(normalizeSubscriptionName(null), '');
      expect(normalizeSubscriptionName('   '), '');
      expect(normalizeSubscriptionName('UPI 12345678'), '');
    });

    test('keeps short alphanumerics that are names, not references', () {
      expect(normalizeSubscriptionName('Jio 5G'), 'jio 5g');
    });
  });

  group('detect', () {
    final now = DateTime(2026, 11, 28);

    test('finds a clean monthly charge', () {
      final found = detect(
        monthly(DateTime(2026, 8, 5), 4, account: 7),
        now: now,
      );

      expect(found, hasLength(1));
      final c = found.single;
      expect(c.key, 'payee:netflix');
      expect(c.payee, 'Netflix');
      expect(c.note, isNull);
      expect(c.amountPaise, 64900);
      expect(c.categoryId, _fun);
      expect(c.accountId, 7);
      expect(c.cadence, SubscriptionCadence.monthly);
      expect(c.occurrences, 4);
      expect(c.lastDate, DateTime(2026, 11, 5));
      expect(c.nextExpectedDate, DateTime(2026, 12, 5));
      expect(c.anchorDay, 5);
      expect(c.confidence, inInclusiveRange(0.0, 1.0));
    });

    test('groups one payee written three different ways', () {
      final found = detect([
        tx(DateTime(2026, 9, 5), payee: 'NETFLIX.COM 12345'),
        tx(DateTime(2026, 10, 5), payee: 'Netflix #99887'),
        tx(DateTime(2026, 11, 5), payee: 'UPI-NETFLIX-402938475'),
      ], now: now);

      expect(found, hasLength(1));
      expect(found.single.occurrences, 3);
      expect(found.single.payee, 'UPI-NETFLIX-402938475');
    });

    test('allows price creep and reports the latest price', () {
      final found = detect([
        tx(DateTime(2026, 8, 5), payee: 'Spotify', amount: 11900),
        tx(DateTime(2026, 9, 5), payee: 'Spotify', amount: 11900),
        tx(DateTime(2026, 10, 5), payee: 'Spotify', amount: 12300),
        tx(DateTime(2026, 11, 5), payee: 'Spotify', amount: 12400),
      ], now: now);

      expect(found, hasLength(1));
      expect(found.single.occurrences, 4);
      expect(found.single.amountPaise, 12400);
    });

    test('a jump past 5 percent splits the series', () {
      final found = detect([
        tx(DateTime(2026, 8, 5), payee: 'Gym', amount: 100000),
        tx(DateTime(2026, 9, 5), payee: 'Gym', amount: 100000),
        tx(DateTime(2026, 10, 5), payee: 'Gym', amount: 150000),
        tx(DateTime(2026, 11, 5), payee: 'Gym', amount: 150000),
      ], now: now);

      expect(found, isEmpty);
    });

    test('tolerates a missed month', () {
      final found = detect([
        tx(DateTime(2026, 6, 5), payee: 'Netflix'),
        tx(DateTime(2026, 7, 5), payee: 'Netflix'),
        tx(DateTime(2026, 9, 5), payee: 'Netflix'),
        tx(DateTime(2026, 10, 5), payee: 'Netflix'),
        tx(DateTime(2026, 11, 5), payee: 'Netflix'),
      ], now: now);

      expect(found, hasLength(1));
      expect(found.single.occurrences, 5);
    });

    test('a one-off big charge at the same merchant does not break it', () {
      final txns = [
        ...monthly(DateTime(2026, 7, 9), 5, payee: 'Amazon', amount: 29900),
        tx(DateTime(2026, 9, 21), payee: 'Amazon', amount: 450000),
        tx(DateTime(2026, 10, 2), payee: 'Amazon', amount: 8000),
      ];

      final found = detect(txns, now: now);

      expect(found, hasLength(1));
      expect(found.single.amountPaise, 29900);
      expect(found.single.occurrences, 5);
    });

    test('rejects weekly noise', () {
      final weekly = [
        for (var i = 0; i < 12; i++)
          tx(
            DateTime(2026, 9, 1).add(Duration(days: 7 * i)),
            payee: 'Blue Tokai',
            amount: 25000,
          ),
      ];

      expect(detect(weekly, now: now), isEmpty);
    });

    test('keeps two merchants with similar names apart', () {
      final txns = [
        ...monthly(DateTime(2026, 8, 3), 4, payee: 'Jio Fiber', amount: 99900),
        ...monthly(
          DateTime(2026, 8, 14),
          4,
          payee: 'Jio Prepaid',
          amount: 29900,
        ),
      ];

      final found = detect(txns, now: now);

      expect(found.map((c) => c.key).toSet(), {
        'payee:jio fiber',
        'payee:jio prepaid',
      });
      expect(found.every((c) => c.occurrences == 4), isTrue);
    });

    test(
      'a regular merchant is not dragged down by a similar irregular one',
      () {
        final txns = [
          ...monthly(DateTime(2026, 8, 3), 4, payee: 'Hotstar', amount: 29900),
          tx(DateTime(2026, 8, 20), payee: 'Hotstar Sports', amount: 29900),
          tx(DateTime(2026, 9, 2), payee: 'Hotstar Sports', amount: 29900),
          tx(DateTime(2026, 11, 20), payee: 'Hotstar Sports', amount: 29900),
        ];

        final found = detect(txns, now: now);

        expect(found.map((c) => c.key), ['payee:hotstar']);
      },
    );

    test('rejects irregular gaps', () {
      final found = detect([
        tx(DateTime(2026, 6, 3), payee: 'Pharmacy'),
        tx(DateTime(2026, 7, 21), payee: 'Pharmacy'),
        tx(DateTime(2026, 8, 25), payee: 'Pharmacy'),
        tx(DateTime(2026, 10, 9), payee: 'Pharmacy'),
        tx(DateTime(2026, 11, 12), payee: 'Pharmacy'),
      ], now: now);

      expect(found, isEmpty);
    });

    test('rejects a quarterly charge', () {
      final found = detect([
        tx(DateTime(2026, 2, 10), payee: 'Insurance'),
        tx(DateTime(2026, 5, 11), payee: 'Insurance'),
        tx(DateTime(2026, 8, 10), payee: 'Insurance'),
        tx(DateTime(2026, 11, 10), payee: 'Insurance'),
      ], now: now);

      expect(found, isEmpty);
    });

    test('rejects two occurrences', () {
      final found = detect(monthly(DateTime(2026, 10, 5), 2), now: now);

      expect(found, isEmpty);
    });

    test('ignores income and rule-made rows', () {
      final txns = [
        for (final t in monthly(DateTime(2026, 8, 5), 4, payee: 'Employer'))
          tx(
            t.occurredAt,
            payee: 'Employer',
            type: TransactionType.income,
            amount: 5000000,
          ),
        for (final t in monthly(DateTime(2026, 8, 6), 4, payee: 'Rent'))
          tx(t.occurredAt, payee: 'Rent', ruleId: 3),
      ];

      expect(detect(txns, now: now), isEmpty);
    });

    test('ignores future-dated rows', () {
      final future = [
        tx(DateTime(2026, 12, 5), payee: 'Future'),
        tx(DateTime(2027, 1, 5), payee: 'Future'),
        tx(DateTime(2027, 2, 5), payee: 'Future'),
      ];

      expect(detect(future, now: now), isEmpty);
    });

    test('only counts charges inside the 14 month lookback', () {
      final longRunning = monthly(DateTime(2025, 6, 5), 18);

      final c = detect(longRunning, now: now).single;

      expect(longRunning.first.occurredAt, DateTime(2025, 6, 5, 10));
      expect(c.occurrences, 14);
    });

    test('a lapsed subscription is not suggested', () {
      final lapsed = monthly(DateTime(2026, 5, 5), 4);

      expect(lapsed.last.occurredAt, DateTime(2026, 8, 5, 10));
      expect(detect(lapsed, now: now), isEmpty);
    });

    test('collapses a charge logged twice on the same day', () {
      final txns = [
        ...monthly(DateTime(2026, 8, 5), 4),
        tx(DateTime(2026, 10, 5, 18), payee: 'Netflix'),
      ];

      final found = detect(txns, now: now);

      expect(found, hasLength(1));
      expect(found.single.occurrences, 4);
    });

    group('next expected date', () {
      test('a charge on the 31st clamps to Feb 28, never Mar 3', () {
        final txns = [
          tx(DateTime(2026, 10, 31), payee: 'Cloud Storage'),
          tx(DateTime(2026, 11, 30), payee: 'Cloud Storage'),
          tx(DateTime(2026, 12, 31), payee: 'Cloud Storage'),
          tx(DateTime(2027, 1, 31), payee: 'Cloud Storage'),
        ];

        final c = detect(txns, now: DateTime(2027, 2, 5)).single;

        expect(c.anchorDay, 31);
        expect(c.nextExpectedDate, DateTime(2027, 2, 28));
      });

      test('uses Feb 29 in a leap year', () {
        final txns = [
          tx(DateTime(2027, 10, 31), payee: 'Cloud Storage'),
          tx(DateTime(2027, 11, 30), payee: 'Cloud Storage'),
          tx(DateTime(2027, 12, 31), payee: 'Cloud Storage'),
          tx(DateTime(2028, 1, 31), payee: 'Cloud Storage'),
        ];

        final c = detect(txns, now: DateTime(2028, 2, 5)).single;

        expect(c.nextExpectedDate, DateTime(2028, 2, 29));
      });

      test('returns to the 31st after a short month', () {
        final txns = [
          tx(DateTime(2026, 12, 31), payee: 'Cloud Storage'),
          tx(DateTime(2027, 1, 31), payee: 'Cloud Storage'),
          tx(DateTime(2027, 2, 28), payee: 'Cloud Storage'),
        ];

        final c = detect(txns, now: DateTime(2027, 3, 2)).single;

        expect(c.anchorDay, 31);
        expect(c.nextExpectedDate, DateTime(2027, 3, 31));
      });

      test('is strictly after today, even when the charge is due today', () {
        final txns = monthly(DateTime(2026, 9, 15), 3);

        final c = detect(txns, now: DateTime(2026, 12, 15, 9)).single;

        expect(c.nextExpectedDate, DateTime(2027, 1, 15));
      });

      test('rolls past a month the user has not logged yet', () {
        final txns = monthly(DateTime(2026, 8, 5), 4);

        final c = detect(txns, now: DateTime(2026, 12, 20)).single;

        expect(c.lastDate, DateTime(2026, 11, 5));
        expect(c.nextExpectedDate, DateTime(2027, 1, 5));
      });

      test('crosses the year end', () {
        final txns = monthly(DateTime(2026, 9, 20), 4);

        final c = detect(txns, now: DateTime(2026, 12, 22)).single;

        expect(c.nextExpectedDate, DateTime(2027, 1, 20));
      });
    });

    group('exclusions', () {
      final txns = monthly(DateTime(2026, 8, 5), 4);

      test('an active rule for the same payee covers it', () {
        final rules = [rule(payee: 'netflix', amount: 99900, category: _food)];

        expect(detect(txns, now: now, rules: rules), isEmpty);
      });

      test(
        'an active rule with the same category and price band covers it',
        () {
          final rules = [rule(amount: 65500)];

          expect(detect(txns, now: now, rules: rules), isEmpty);
        },
      );

      test('a rule for a different merchant at the same price does not', () {
        final rules = [rule(payee: 'Prime Video')];

        expect(detect(txns, now: now, rules: rules), hasLength(1));
      });

      test('a rule in another category at a very different price does not', () {
        final rules = [rule(category: _food, amount: 200000)];

        expect(detect(txns, now: now, rules: rules), hasLength(1));
      });

      test('an inactive rule does not cover it', () {
        final rules = [rule(payee: 'Netflix', active: false)];

        expect(detect(txns, now: now, rules: rules), hasLength(1));
      });

      test('an income rule does not cover it', () {
        final rules = [rule(payee: 'Netflix', type: TransactionType.income)];

        expect(detect(txns, now: now, rules: rules), hasLength(1));
      });

      test('a dismissed key is dropped, other keys survive', () {
        final both = [
          ...txns,
          ...monthly(DateTime(2026, 8, 12), 4, payee: 'Spotify', amount: 11900),
        ];

        final found = detect(both, now: now, dismissed: {'payee:netflix'});

        expect(found.map((c) => c.key), ['payee:spotify']);
      });
    });

    group('no payee', () {
      test('falls back to the note', () {
        final found = detect(
          monthly(
            DateTime(2026, 8, 1),
            4,
            payee: null,
            note: 'Rent',
            amount: 1500000,
            category: _food,
          ),
          now: now,
        );

        expect(found, hasLength(1));
        expect(found.single.key, 'note:rent');
        expect(found.single.payee, isNull);
        expect(found.single.note, 'Rent');
      });

      test('falls back to category and amount', () {
        final found = detect(
          monthly(
            DateTime(2026, 8, 1),
            4,
            payee: null,
            amount: 50000,
            category: _food,
          ),
          now: now,
        );

        expect(found, hasLength(1));
        expect(found.single.key, 'cat:$_food');
        expect(found.single.payee, isNull);
        expect(found.single.note, isNull);
        expect(found.single.amountPaise, 50000);
      });

      test('a nameless rule in the same category covers it', () {
        final found = detect(
          monthly(DateTime(2026, 8, 1), 4, payee: null, category: _food),
          now: now,
          rules: [rule(category: _food)],
        );

        expect(found, isEmpty);
      });

      test('named candidates rank above nameless ones of equal shape', () {
        final txns = [
          ...monthly(DateTime(2026, 8, 1), 4, payee: null, category: _food),
          ...monthly(DateTime(2026, 8, 2), 4, payee: 'Netflix'),
        ];

        final found = detect(txns, now: now);

        expect(found.map((c) => c.key), ['payee:netflix', 'cat:$_food']);
      });
    });

    test('picks the most common category and account', () {
      final txns = [
        tx(DateTime(2026, 8, 5), payee: 'Netflix', category: _food, account: 1),
        tx(DateTime(2026, 9, 5), payee: 'Netflix', category: _fun, account: 2),
        tx(DateTime(2026, 10, 5), payee: 'Netflix', category: _fun),
        tx(DateTime(2026, 11, 5), payee: 'Netflix', category: _fun, account: 2),
      ];

      final c = detect(txns, now: now).single;

      expect(c.categoryId, _fun);
      expect(c.accountId, 2);
    });

    test('is deterministic and sorted by confidence then amount', () {
      final txns = [
        ...monthly(DateTime(2026, 9, 3), 3, payee: 'Cheap', amount: 10000),
        ...monthly(DateTime(2026, 7, 3), 5, payee: 'Solid', amount: 20000),
        ...monthly(DateTime(2026, 9, 4), 3, payee: 'Pricey', amount: 90000),
      ];

      final first = detect(txns, now: now);
      final second = detect(txns.reversed.toList(), now: now);

      expect(first.map((c) => c.key), [
        'payee:solid',
        'payee:pricey',
        'payee:cheap',
      ]);
      expect(second.map((c) => c.key), first.map((c) => c.key));
    });
  });
}
