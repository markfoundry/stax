import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late int categoryId;

  setUp(() async {
    db = openTestDatabase();
    categoryId = await db.categoryRepository.create(
      CategoriesCompanion.insert(
        name: 'Bills',
        color: '#FF7043',
        icon: 'receipt',
        kind: CategoryKind.expense,
      ),
    );
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<int> addRule({
    required DateTime nextRunAt,
    RecurringFrequency frequency = RecurringFrequency.monthly,
    int interval = 1,
    DateTime? endAt,
    bool active = true,
    int? anchorDay,
  }) => db.recurringRuleRepository.create(
    RecurringRulesCompanion.insert(
      amountPaise: 50000,
      type: TransactionType.expense,
      categoryId: categoryId,
      frequency: frequency,
      interval: Value(interval),
      nextRunAt: nextRunAt,
      endAt: Value(endAt),
      active: Value(active),
      anchorDay: anchorDay == null ? const Value.absent() : Value(anchorDay),
    ),
  );

  Future<List<DateTime>> posted() async =>
      ((await db.transactionRepository.getAll()).map(
        (t) => t.occurredAt,
      )).toList()..sort();

  group('generateDueTransactions', () {
    test('two callers at once post each occurrence once', () async {
      await addRule(nextRunAt: DateTime(2026, 11, 1));
      final asOf = DateTime(2026, 12, 2, 0, 5);

      // Cold start, resume and the midnight tick can all land together.
      await Future.wait([
        db.recurringRuleRepository.generateDueTransactions(asOf: asOf),
        db.recurringRuleRepository.generateDueTransactions(asOf: asOf),
        db.recurringRuleRepository.generateDueTransactions(asOf: asOf),
      ]);

      expect(await posted(), [DateTime(2026, 11, 1), DateTime(2026, 12, 1)]);
    });

    test('running again right after posts nothing new', () async {
      await addRule(nextRunAt: DateTime(2026, 11, 1));
      final asOf = DateTime(2026, 11, 15);
      final first = await db.recurringRuleRepository.generateDueTransactions(
        asOf: asOf,
      );
      final second = await db.recurringRuleRepository.generateDueTransactions(
        asOf: asOf,
      );
      expect(first, hasLength(1));
      expect(second, isEmpty);
      expect(await posted(), hasLength(1));
    });

    test(
      'a rule whose first run is today posts once, at its own time',
      () async {
        final id = await addRule(nextRunAt: DateTime(2026, 11, 28));
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2026, 11, 28, 9),
        );
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2026, 11, 28, 23, 59, 59),
        );
        expect(await posted(), [DateTime(2026, 11, 28)]);
        final rule = await db.recurringRuleRepository.getById(id);
        expect(rule!.nextRunAt, DateTime(2026, 12, 28));
      },
    );

    test(
      'a rule due at the very next midnight is not due a second early',
      () async {
        await addRule(nextRunAt: DateTime(2026, 12, 1));
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2026, 11, 30, 23, 59, 59),
        );
        expect(await posted(), isEmpty);
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2026, 12, 1),
        );
        expect(await posted(), [DateTime(2026, 12, 1)]);
      },
    );

    test(
      'three months closed: every missed month once, dates intact',
      () async {
        final id = await addRule(nextRunAt: DateTime(2026, 8, 15));
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2026, 11, 20),
        );
        expect(await posted(), [
          DateTime(2026, 8, 15),
          DateTime(2026, 9, 15),
          DateTime(2026, 10, 15),
          DateTime(2026, 11, 15),
        ]);
        final rule = await db.recurringRuleRepository.getById(id);
        expect(rule!.nextRunAt, DateTime(2026, 12, 15));
      },
    );

    test('catching up across a year end lands on the right year', () async {
      await addRule(nextRunAt: DateTime(2026, 11, 30));
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2027, 2, 1),
      );
      expect(await posted(), [
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 30),
        DateTime(2027, 1, 30),
      ]);
    });

    test('the 31st clamps through short months and returns to 31', () async {
      final id = await addRule(nextRunAt: DateTime(2027, 1, 31));
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2027, 5, 31, 12),
      );
      expect(await posted(), [
        DateTime(2027, 1, 31),
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 31),
        DateTime(2027, 4, 30),
        DateTime(2027, 5, 31),
      ]);
      final rule = await db.recurringRuleRepository.getById(id);
      expect(rule!.anchorDay, 31);
      expect(rule.nextRunAt, DateTime(2027, 6, 30));
    });

    test('the 31st in a leap year clamps to the 29th', () async {
      await addRule(nextRunAt: DateTime(2028, 1, 31));
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2028, 3, 1),
      );
      expect(await posted(), [DateTime(2028, 1, 31), DateTime(2028, 2, 29)]);
    });

    test(
      'a yearly 29 Feb rule returns to the 29th in the next leap year',
      () async {
        await addRule(
          nextRunAt: DateTime(2028, 2, 29),
          frequency: RecurringFrequency.yearly,
        );
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2032, 3, 1),
        );
        expect(await posted(), [
          DateTime(2028, 2, 29),
          DateTime(2029, 2, 28),
          DateTime(2030, 2, 28),
          DateTime(2031, 2, 28),
          DateTime(2032, 2, 29),
        ]);
      },
    );

    test('a paused rule posts nothing while paused', () async {
      await addRule(nextRunAt: DateTime(2026, 8, 15), active: false);
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 11, 20),
      );
      expect(await posted(), isEmpty);
    });

    test(
      'the end date is inclusive, then the rule switches itself off',
      () async {
        final id = await addRule(
          nextRunAt: DateTime(2026, 9, 15),
          endAt: DateTime(2026, 11, 15),
        );
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2027, 3, 1),
        );
        expect(await posted(), [
          DateTime(2026, 9, 15),
          DateTime(2026, 10, 15),
          DateTime(2026, 11, 15),
        ]);
        expect((await db.recurringRuleRepository.getById(id))!.active, isFalse);
      },
    );
  });

  group('editing a rule', () {
    test(
      'resuming a paused rule does not back-post the paused months',
      () async {
        appNow = () => DateTime(2026, 11, 20);
        final id = await addRule(
          nextRunAt: DateTime(2026, 8, 15),
          active: false,
        );

        // Same date, switch back on: what the edit form sends.
        await db.recurringRuleRepository.updateRecurringRule(
          id,
          RecurringRulesCompanion(
            nextRunAt: Value(DateTime(2026, 8, 15)),
            active: const Value(true),
          ),
        );
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2026, 11, 20),
        );

        expect(await posted(), isEmpty);
        final rule = await db.recurringRuleRepository.getById(id);
        expect(rule!.nextRunAt, DateTime(2026, 12, 15));
        expect(rule.active, isTrue);
      },
    );

    test(
      'resuming keeps a 31st anchor through the skipped short months',
      () async {
        appNow = () => DateTime(2027, 3, 10);
        final id = await addRule(
          nextRunAt: DateTime(2027, 1, 31),
          active: false,
        );
        await db.recurringRuleRepository.updateRecurringRule(
          id,
          RecurringRulesCompanion(
            nextRunAt: Value(DateTime(2027, 1, 31)),
            active: const Value(true),
          ),
        );
        final rule = await db.recurringRuleRepository.getById(id);
        expect(rule!.nextRunAt, DateTime(2027, 3, 31));
        expect(rule.anchorDay, 31);
      },
    );

    test('a date picked on purpose while resuming still back-posts', () async {
      appNow = () => DateTime(2026, 11, 20);
      final id = await addRule(nextRunAt: DateTime(2026, 8, 15), active: false);
      await db.recurringRuleRepository.updateRecurringRule(
        id,
        RecurringRulesCompanion(
          nextRunAt: Value(DateTime(2026, 10, 1)),
          active: const Value(true),
        ),
      );
      await db.recurringRuleRepository.generateDueTransactions(
        asOf: DateTime(2026, 11, 20),
      );
      expect(await posted(), [DateTime(2026, 10, 1), DateTime(2026, 11, 1)]);
    });

    test(
      'an amount edit while the next run sits on Feb 28 keeps the 31st',
      () async {
        final id = await addRule(nextRunAt: DateTime(2027, 1, 31));
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2027, 1, 31, 12),
        );
        final clamped = (await db.recurringRuleRepository.getById(id))!;
        expect(clamped.nextRunAt, DateTime(2027, 2, 28));

        // The form always sends the date back alongside the edited amount.
        await db.recurringRuleRepository.updateRecurringRule(
          id,
          RecurringRulesCompanion(
            amountPaise: const Value(60000),
            nextRunAt: Value(clamped.nextRunAt),
          ),
        );
        await db.recurringRuleRepository.generateDueTransactions(
          asOf: DateTime(2027, 3, 31, 12),
        );
        expect(await posted(), [
          DateTime(2027, 1, 31),
          DateTime(2027, 2, 28),
          DateTime(2027, 3, 31),
        ]);
      },
    );

    test('moving the date still re-anchors the rule', () async {
      final id = await addRule(nextRunAt: DateTime(2027, 1, 31));
      await db.recurringRuleRepository.updateRecurringRule(
        id,
        RecurringRulesCompanion(nextRunAt: Value(DateTime(2027, 2, 10))),
      );
      expect((await db.recurringRuleRepository.getById(id))!.anchorDay, 10);
    });
  });
}
