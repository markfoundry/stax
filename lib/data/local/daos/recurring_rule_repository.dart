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

  /// Materializes every occurrence a due rule has missed into
  /// [Transactions] rows (linked back via `recurringRuleId`), then advances
  /// `nextRunAt` past [asOf]. A rule whose `endAt` has passed is
  /// deactivated instead of rescheduled. Returns the created transaction
  /// ids.
  ///
  /// Catches up EVERY missed period, not just one: a monthly rule last run
  /// in January, first seen again in April, owes three transactions. The
  /// previous single-step version left `nextRunAt` still in the past, so a
  /// user returning after a gap silently lost every occurrence but one -
  /// and the rule stayed permanently behind, since each later call also
  /// advanced only a single period.
  ///
  /// Called on app start and on resume/midnight (see `_StaxAppState`);
  /// this repository knows how to catch a rule up, not when to do so.
  Future<List<int>> generateDueTransactions({DateTime? asOf}) async {
    final now = asOf ?? DateTime.now();
    final due = await dueRules(asOf: now);
    final createdIds = <int>[];

    await transaction(() async {
      for (final rule in due) {
        var runAt = rule.nextRunAt;
        var posted = 0;

        while (!runAt.isAfter(now) && posted < _maxCatchUpPerRule) {
          if (rule.endAt != null && runAt.isAfter(rule.endAt!)) break;

          final txId = await attachedDatabase.transactionRepository.create(
            TransactionsCompanion.insert(
              amountPaise: rule.amountPaise,
              type: rule.type,
              categoryId: rule.categoryId,
              accountId: Value(rule.accountId),
              payee: Value(rule.payee),
              note: Value(rule.note),
              occurredAt: runAt,
              recurringRuleId: Value(rule.id),
            ),
          );
          createdIds.add(txId);
          posted++;

          // TODO(anchor): pass the rule's stored anchor day once the
          // RecurringRules.anchorDay column lands (blocked on drift codegen
          // - see AUDIT.md). Until then the anchor falls back to the
          // current occurrence's day, so a rule clamped into a short month
          // stays on the clamped day (Jan 31 -> Feb 28 -> Mar 28) instead
          // of returning to the 31st. The period-skipping bug this
          // replaced was far worse.
          var next = _nextOccurrence(runAt, rule.frequency, rule.interval);
          // Guard against a zero/negative interval looping forever.
          if (!next.isAfter(runAt)) {
            next = runAt.add(const Duration(days: 1));
          }
          runAt = next;
        }

        final pastEnd = rule.endAt != null && runAt.isAfter(rule.endAt!);
        await updateRecurringRule(
          rule.id,
          RecurringRulesCompanion(
            nextRunAt: Value(runAt),
            active: pastEnd ? const Value(false) : const Value(true),
          ),
        );
      }
    });

    return createdIds;
  }

  /// Ceiling on how many occurrences one rule can post in a single
  /// catch-up. Only reachable by a rule left un-run for an implausibly
  /// long time (a daily rule needs over a year); it exists so a corrupt
  /// date can't spin out thousands of rows in one transaction. Anything
  /// still outstanding is posted on the next call.
  static const _maxCatchUpPerRule = 400;

  /// The occurrence after [from]. [anchorDay] is the rule's intended
  /// day-of-month (see `RecurringRules.anchorDay`); null falls back to
  /// [from]'s own day, which is correct for daily/weekly and for any rule
  /// whose anchor has never been clamped.
  DateTime _nextOccurrence(
    DateTime from,
    RecurringFrequency frequency,
    int interval, {
    int? anchorDay,
  }) {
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
      // Monthly/yearly clamp to the target month's last day instead of
      // letting DateTime normalize an overflowing day into the NEXT month.
      // Unclamped, a rule anchored on the 31st advanced from Jan 31 lands
      // on Mar 3 - skipping February entirely and permanently relocating
      // the rule to the 3rd, since the bad date is written back to the DB.
      case RecurringFrequency.monthly:
        return _clampedToMonth(
          year: from.year,
          month: from.month + step,
          day: anchorDay ?? from.day,
          timeOf: from,
        );
      case RecurringFrequency.yearly:
        return _clampedToMonth(
          year: from.year + step,
          month: from.month,
          day: anchorDay ?? from.day,
          timeOf: from,
        );
    }
  }

  /// [year]-[month]-[day] with [day] pulled back to the last real day of
  /// that month when it overflows (Feb 31 -> Feb 28/29), keeping the
  /// wall-clock time from [timeOf]. Out-of-range [month] values normalize
  /// across the year boundary as usual, so `month: 13` is next January.
  DateTime _clampedToMonth({
    required int year,
    required int month,
    required int day,
    required DateTime timeOf,
  }) {
    // Day 0 of the following month is the last day of this one, and
    // DateTime normalizes the month overflow for us.
    final lastDayOfMonth = DateTime(year, month + 1, 0).day;
    return DateTime(
      year,
      month,
      day > lastDayOfMonth ? lastDayOfMonth : day,
      timeOf.hour,
      timeOf.minute,
      timeOf.second,
    );
  }
}
