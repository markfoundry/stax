import 'package:drift/drift.dart' show Value;

import '../data/local/app_database.dart';
import '../data/local/daos/recurring_rule_repository.dart';
import '../data/local/enums.dart';
import 'subscription_detector.dart';

/// Turns a detected [candidate] into a monthly recurring rule.
///
/// `nextRunAt` is the next expected charge (always after today), so the rule
/// never posts the charge the user already logged. `anchorDay` is passed
/// explicitly: left out, the repository would derive it from `nextRunAt`,
/// and a 31st charge landing on Feb 28 would be anchored to the 28th for good.
Future<int> addSubscriptionAsRecurring(
  RecurringRuleRepository repository,
  SubscriptionCandidate candidate,
) {
  return repository.create(
    RecurringRulesCompanion.insert(
      amountPaise: candidate.amountPaise,
      type: TransactionType.expense,
      categoryId: candidate.categoryId,
      accountId: Value(candidate.accountId),
      payee: Value(candidate.payee),
      note: Value(candidate.note),
      frequency: RecurringFrequency.monthly,
      nextRunAt: candidate.nextExpectedDate,
      anchorDay: Value(candidate.anchorDay),
    ),
  );
}
