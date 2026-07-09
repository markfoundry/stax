import 'package:drift/drift.dart';

import '../app_database.dart';
import '../enums.dart';
import '../tables.dart';

part 'recurring_rule_repository.g.dart';

@DriftAccessor(tables: [RecurringRules])
class RecurringRuleRepository extends DatabaseAccessor<AppDatabase>
    with _$RecurringRuleRepositoryMixin {
  RecurringRuleRepository(super.db);

  Future<int> create(RecurringRulesCompanion entry) =>
      into(recurringRules).insert(entry);

  Future<RecurringRule?> getById(int id) =>
      (select(
        recurringRules,
      )..where((r) => r.id.equals(id))).getSingleOrNull();

  Future<List<RecurringRule>> getAll() => select(recurringRules).get();

  Stream<List<RecurringRule>> watchAll() => select(recurringRules).watch();

  Future<int> updateRecurringRule(int id, RecurringRulesCompanion entry) =>
      (update(recurringRules)..where((r) => r.id.equals(id))).write(entry);

  Future<int> deleteRecurringRule(int id) =>
      (delete(recurringRules)..where((r) => r.id.equals(id))).go();

  /// Active rules whose [RecurringRules.nextRunAt] has arrived.
  Future<List<RecurringRule>> dueRules({DateTime? asOf}) {
    final now = asOf ?? DateTime.now();
    return (select(recurringRules)..where(
      (r) => r.active.equals(true) & r.nextRunAt.isSmallerOrEqualValue(now),
    )).get();
  }

  /// Materializes every due rule into a [Transactions] row (linked back via
  /// `recurringRuleId`), then advances `nextRunAt` past [asOf]. A rule with
  /// an `endAt` that the new `nextRunAt` would pass is deactivated instead
  /// of rescheduled. Returns the ids of the created transactions.
  ///
  /// Intended to be called on app start / a periodic timer by the (future)
  /// UI layer - this repository only knows how to catch a rule up, not
  /// when to do so.
  Future<List<int>> generateDueTransactions({DateTime? asOf}) async {
    final now = asOf ?? DateTime.now();
    final due = await dueRules(asOf: now);
    final createdIds = <int>[];

    await transaction(() async {
      for (final rule in due) {
        final txId = await attachedDatabase.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: rule.amountPaise,
            type: rule.type,
            categoryId: rule.categoryId,
            accountId: Value(rule.accountId),
            payee: Value(rule.payee),
            note: Value(rule.note),
            occurredAt: rule.nextRunAt,
            recurringRuleId: Value(rule.id),
          ),
        );
        createdIds.add(txId);

        var next = _nextOccurrence(rule.nextRunAt, rule.frequency, rule.interval);
        // Guard against a zero/negative interval looping forever.
        if (!next.isAfter(rule.nextRunAt)) {
          next = rule.nextRunAt.add(const Duration(days: 1));
        }
        final pastEnd = rule.endAt != null && next.isAfter(rule.endAt!);

        await updateRecurringRule(
          rule.id,
          RecurringRulesCompanion(
            nextRunAt: Value(next),
            active: pastEnd ? const Value(false) : const Value(true),
          ),
        );
      }
    });

    return createdIds;
  }

  DateTime _nextOccurrence(
    DateTime from,
    RecurringFrequency frequency,
    int interval,
  ) {
    final step = interval < 1 ? 1 : interval;
    switch (frequency) {
      case RecurringFrequency.daily:
        return DateTime(
          from.year,
          from.month,
          from.day + step,
          from.hour,
          from.minute,
          from.second,
        );
      case RecurringFrequency.weekly:
        return DateTime(
          from.year,
          from.month,
          from.day + 7 * step,
          from.hour,
          from.minute,
          from.second,
        );
      case RecurringFrequency.monthly:
        return DateTime(
          from.year,
          from.month + step,
          from.day,
          from.hour,
          from.minute,
          from.second,
        );
      case RecurringFrequency.yearly:
        return DateTime(
          from.year + step,
          from.month,
          from.day,
          from.hour,
          from.minute,
          from.second,
        );
    }
  }
}
