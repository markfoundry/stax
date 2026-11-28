import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/data/local/app_database.dart';

import '../services/subscription_detector.dart';
import 'database_providers.dart';
import 'transaction_providers.dart';

/// What the user has waved away. Lives in shared_preferences, not the
/// database: it is a UI nicety, not data worth a schema change.
@immutable
class SubscriptionPrefs {
  /// Dismissal keys from [SubscriptionCandidate.key].
  final Set<String> dismissed;
  final DateTime? homeRowDismissedAt;

  const SubscriptionPrefs({this.dismissed = const {}, this.homeRowDismissedAt});

  /// How long the Home row stays hidden once dismissed.
  static const homeRowHideDays = 14;

  SubscriptionPrefs copyWith({
    Set<String>? dismissed,
    DateTime? homeRowDismissedAt,
  }) => SubscriptionPrefs(
    dismissed: dismissed ?? this.dismissed,
    homeRowDismissedAt: homeRowDismissedAt ?? this.homeRowDismissedAt,
  );

  bool homeRowHiddenAt(DateTime now) {
    final at = homeRowDismissedAt;
    return at != null && now.difference(at).inDays < homeRowHideDays;
  }
}

class SubscriptionPrefsNotifier extends AsyncNotifier<SubscriptionPrefs> {
  static const dismissedKey = 'subscription_dismissed_keys';
  static const homeRowKey = 'subscription_home_row_dismissed_ms';

  @override
  Future<SubscriptionPrefs> build() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(homeRowKey);
      return SubscriptionPrefs(
        dismissed: (prefs.getStringList(dismissedKey) ?? const []).toSet(),
        homeRowDismissedAt: ms == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(ms),
      );
    } catch (e) {
      // No plugin in widget tests, or a blocked store: nothing dismissed.
      debugPrint('SubscriptionPrefsNotifier.build: using defaults ($e)');
      return const SubscriptionPrefs();
    }
  }

  Future<SubscriptionPrefs> get _current => future;

  Future<void> dismiss(String key) async {
    final current = await _current;
    await _saveDismissed(current, {...current.dismissed, key});
  }

  Future<void> restore(String key) async {
    final current = await _current;
    await _saveDismissed(current, {...current.dismissed}..remove(key));
  }

  Future<void> hideHomeRow(DateTime now) async {
    final current = await _current;
    state = AsyncData(current.copyWith(homeRowDismissedAt: now));
    await _write((p) => p.setInt(homeRowKey, now.millisecondsSinceEpoch));
  }

  Future<void> _saveDismissed(SubscriptionPrefs current, Set<String> next) {
    state = AsyncData(current.copyWith(dismissed: next));
    return _write((p) => p.setStringList(dismissedKey, next.toList()..sort()));
  }

  Future<void> _write(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } catch (e) {
      debugPrint('SubscriptionPrefsNotifier: write skipped ($e)');
    }
  }
}

final subscriptionPrefsProvider =
    AsyncNotifierProvider<SubscriptionPrefsNotifier, SubscriptionPrefs>(
      SubscriptionPrefsNotifier.new,
    );

/// Expense history the detector reads. Re-created on a month rollover so the
/// lookback window moves with the calendar.
final subscriptionHistoryProvider = StreamProvider<List<Transaction>>((ref) {
  ref.watch(currentMonthProvider);
  final now = DateTime.now();
  // One month wider than the detector's own cutoff; it trims exactly.
  final since = DateTime(
    now.year,
    now.month - SubscriptionDetector.lookbackMonths - 1,
  );
  return ref.watch(transactionRepositoryProvider).watchExpensesSince(since);
});

/// Suggested subscriptions, best first. Empty until history, rules and the
/// dismissals have all loaded, so a dismissed one never flashes in.
final subscriptionCandidatesProvider = Provider<List<SubscriptionCandidate>>((
  ref,
) {
  final history = ref.watch(subscriptionHistoryProvider).value;
  final rules = ref.watch(recurringRulesProvider).value;
  final prefs = ref.watch(subscriptionPrefsProvider).value;
  if (history == null || rules == null || prefs == null) return const [];
  return const SubscriptionDetector().detect(
    transactions: history,
    rules: rules,
    dismissed: prefs.dismissed,
    now: DateTime.now(),
  );
});
