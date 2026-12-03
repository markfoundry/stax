import '../data/local/app_database.dart';
import '../data/local/enums.dart';
import '../data/local/utils/month_range.dart';

/// Only monthly: a yearly charge needs 3 sightings (2+ years) and the lookback
/// is 14 months, so yearly cannot be detected reliably yet.
enum SubscriptionCadence { monthly }

/// A repeating charge found in the expense history, not yet a recurring rule.
class SubscriptionCandidate {
  /// Stable dismissal key: `payee:<name>`, `note:<name>` or `cat:<id>`.
  final String key;

  /// Latest original-cased payee, when the group was keyed by payee.
  final String? payee;

  /// Latest note, only when the group was keyed by note.
  final String? note;

  /// The latest consistent amount, so a price rise shows the current price.
  final int amountPaise;
  final int categoryId;
  final int? accountId;
  final SubscriptionCadence cadence;
  final int occurrences;
  final DateTime lastDate;

  /// First expected charge after today, midnight local, never in the past.
  final DateTime nextExpectedDate;

  /// Day of month the charge sits on; keeps a clamped Feb 28 from dragging a
  /// 31st charge down to the 28th for good.
  final int anchorDay;
  final double confidence;

  const SubscriptionCandidate({
    required this.key,
    required this.payee,
    required this.note,
    required this.amountPaise,
    required this.categoryId,
    required this.accountId,
    required this.cadence,
    required this.occurrences,
    required this.lastDate,
    required this.nextExpectedDate,
    required this.anchorDay,
    required this.confidence,
  });
}

/// Lower-cased words of [raw] with reference noise removed ("UPI-NETFLIX-
/// 402938475" -> "netflix"). Words stay, so "jio fiber" and "jio prepaid"
/// never merge. Empty when nothing meaningful is left.
String normalizeSubscriptionName(String? raw) {
  if (raw == null) return '';
  final words = <String>[];
  for (final token in raw.toLowerCase().split(_separators)) {
    if (token.isEmpty || _noiseWords.contains(token)) continue;
    if (_allDigits.hasMatch(token)) continue;
    final trailing = _wordThenDigits.firstMatch(token);
    if (trailing != null) {
      final word = trailing.group(1)!;
      if (!_noiseWords.contains(word)) words.add(word);
      continue;
    }
    if (_digitCount(token) >= 2) continue;
    words.add(token);
  }
  return words.join(' ');
}

/// The dismissal/grouping key for one transaction or rule: payee, then note,
/// then category alone.
String subscriptionKeyFor({
  String? payee,
  String? note,
  required int categoryId,
}) {
  final byPayee = normalizeSubscriptionName(payee);
  if (byPayee.isNotEmpty) return 'payee:$byPayee';
  final byNote = normalizeSubscriptionName(note);
  if (byNote.isNotEmpty) return 'note:$byNote';
  return 'cat:$categoryId';
}

final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _allDigits = RegExp(r'^\p{N}+$', unicode: true);
final _wordThenDigits = RegExp(r'^(\p{L}{3,})\p{N}+$', unicode: true);
final _digit = RegExp(r'\p{N}', unicode: true);

int _digitCount(String s) => _digit.allMatches(s).length;

const _noiseWords = {
  'upi',
  'pos',
  'ecom',
  'txn',
  'ref',
  'www',
  'com',
  'pvt',
  'ltd',
  'private',
  'limited',
  'india',
  'llp',
  'inc',
  'the',
};

/// Finds monthly subscriptions in expense history. Pure and deterministic:
/// the clock is the `now` argument, nothing is read from a global.
class SubscriptionDetector {
  const SubscriptionDetector();

  static const lookbackMonths = 14;
  static const minOccurrences = 3;

  /// Monthly gap band in days, and how far past the last charge a series
  /// can be before it counts as lapsed.
  static const _minGapDays = 27;
  static const _maxGapDays = 35;
  static const _maxSkippedMonths = 3;
  static const _maxDaysSinceLast = 45;

  /// Amounts within 5% of a series' centre belong to it: `|a-c| * 20 <= c`.
  static const _amountBandDivisor = 20;

  List<SubscriptionCandidate> detect({
    required List<Transaction> transactions,
    required List<RecurringRule> rules,
    required Set<String> dismissed,
    required DateTime now,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final cutoff = _clampedDate(
      today.year,
      today.month - lookbackMonths,
      today.day,
    );
    final tomorrow = DateTime(today.year, today.month, today.day + 1);

    final groups = <String, List<Transaction>>{};
    for (final t in transactions) {
      if (t.type != TransactionType.expense) continue;
      // Rule-made rows are not user evidence, and would bring back a rule
      // the user deactivated.
      if (t.recurringRuleId != null) continue;
      if (t.amountPaise <= 0) continue;
      if (t.occurredAt.isBefore(cutoff) || !t.occurredAt.isBefore(tomorrow)) {
        continue;
      }
      final key = subscriptionKeyFor(
        payee: t.payee,
        note: t.note,
        categoryId: t.categoryId,
      );
      if (dismissed.contains(key)) continue;
      groups.putIfAbsent(key, () => []).add(t);
    }

    final activeExpenseRules = [
      for (final r in rules)
        if (r.active && r.type == TransactionType.expense) _RuleView(r),
    ];

    final found = <SubscriptionCandidate>[];
    for (final entry in groups.entries) {
      final series = _bestSeries(entry.value, today);
      if (series == null) continue;
      final candidate = _toCandidate(entry.key, series, today);
      if (_isCovered(candidate, activeExpenseRules)) continue;
      found.add(candidate);
    }

    found.sort((a, b) {
      final byConfidence = b.confidence.compareTo(a.confidence);
      if (byConfidence != 0) return byConfidence;
      final byAmount = b.amountPaise.compareTo(a.amountPaise);
      if (byAmount != 0) return byAmount;
      return a.key.compareTo(b.key);
    });
    return found;
  }

  /// The strongest amount cluster in [group] that repeats monthly. Clustering
  /// by amount first keeps a Prime plan from drowning in unrelated purchases
  /// at the same merchant.
  _Series? _bestSeries(List<Transaction> group, DateTime today) {
    final centres = {for (final t in group) t.amountPaise}.toList()..sort();
    _Series? best;
    for (final centre in centres) {
      final members = [
        for (final t in group)
          if ((t.amountPaise - centre).abs() * _amountBandDivisor <= centre) t,
      ];
      final series = _evaluate(members, today);
      if (series == null) continue;
      if (best == null || series.beats(best)) best = series;
    }
    return best;
  }

  _Series? _evaluate(List<Transaction> members, DateTime today) {
    final sorted = [...members]
      ..sort((a, b) {
        final byTime = a.occurredAt.compareTo(b.occurredAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });

    // One occurrence per calendar day: a charge logged twice is still one.
    final occurrences = <Transaction>[];
    for (final t in sorted) {
      if (occurrences.isNotEmpty &&
          _dayNumber(occurrences.last.occurredAt) == _dayNumber(t.occurredAt)) {
        continue;
      }
      occurrences.add(t);
    }
    if (occurrences.length < minOccurrences) return null;

    final gaps = [
      for (var i = 1; i < occurrences.length; i++)
        _dayNumber(occurrences[i].occurredAt) -
            _dayNumber(occurrences[i - 1].occurredAt),
    ];
    final monthsPerGap = gaps.map(_monthsInGap).toList();
    final regular = monthsPerGap.where((m) => m == 1).length;
    final irregular = monthsPerGap.where((m) => m == null).length;

    final medianGap = _median(gaps);
    if (medianGap < _minGapDays || medianGap > _maxGapDays) return null;
    if (regular < 2) return null;
    // One stray gap is forgiven once there is enough history to call it one.
    final allowedIrregular = gaps.length >= 4 ? 1 : 0;
    if (irregular > allowedIrregular) return null;

    final last = occurrences.last;
    final lastDay = DateTime(
      last.occurredAt.year,
      last.occurredAt.month,
      last.occurredAt.day,
    );
    if (_dayNumber(today) - _dayNumber(lastDay) > _maxDaysSinceLast) {
      return null;
    }

    return _Series(
      occurrences: occurrences,
      regularGaps: regular,
      gapCount: gaps.length,
    );
  }

  /// How many months a [gapDays] gap spans: 1 for a normal cycle, 2-3 for a
  /// skipped month, null when it fits no whole number of months.
  int? _monthsInGap(int gapDays) {
    for (var months = 1; months <= _maxSkippedMonths; months++) {
      if (gapDays >= _minGapDays * months && gapDays <= _maxGapDays * months) {
        return months;
      }
    }
    return null;
  }

  SubscriptionCandidate _toCandidate(
    String key,
    _Series series,
    DateTime today,
  ) {
    final occ = series.occurrences;
    final latest = occ.last;
    final anchorDay = _anchorDay([for (final t in occ) t.occurredAt]);
    final lastDate = DateTime(
      latest.occurredAt.year,
      latest.occurredAt.month,
      latest.occurredAt.day,
    );

    var months = 1;
    var next = _clampedDate(lastDate.year, lastDate.month + months, anchorDay);
    while (!next.isAfter(today)) {
      months++;
      next = _clampedDate(lastDate.year, lastDate.month + months, anchorDay);
    }

    final amounts = {for (final t in occ) t.amountPaise};
    final countScore = (occ.length.clamp(0, 6)) / 6;
    final gapScore = series.regularGaps / series.gapCount;
    final amountScore = amounts.length == 1 ? 1.0 : 0.5;
    var confidence = 0.4 * countScore + 0.4 * gapScore + 0.2 * amountScore;
    if (!key.startsWith('payee:')) confidence -= 0.15;

    return SubscriptionCandidate(
      key: key,
      payee: key.startsWith('payee:') ? _latestText(occ, (t) => t.payee) : null,
      note: key.startsWith('note:') ? _latestText(occ, (t) => t.note) : null,
      amountPaise: latest.amountPaise,
      categoryId: _mode([for (final t in occ) t.categoryId])!,
      accountId: _mode([
        for (final t in occ)
          if (t.accountId != null) t.accountId!,
      ]),
      cadence: SubscriptionCadence.monthly,
      occurrences: occ.length,
      lastDate: lastDate,
      nextExpectedDate: next,
      anchorDay: anchorDay,
      confidence: confidence.clamp(0.0, 1.0).toDouble(),
    );
  }

  /// The day of month that explains the most occurrences once a short month
  /// is allowed to clamp it (31 explains Nov 30), preferring the one that
  /// explains the newest occurrence, then the higher day.
  int _anchorDay(List<DateTime> dates) {
    var bestDay = dates.last.day;
    var bestScore = (-1, -1, -1);
    for (final day in {for (final d in dates) d.day}) {
      var explained = 0;
      var explainsNewest = 0;
      for (var i = 0; i < dates.length; i++) {
        final d = dates[i];
        final last = daysInMonth(d.year, d.month);
        if (d.day == (day < last ? day : last)) {
          explained++;
          if (i == dates.length - 1) explainsNewest = 1;
        }
      }
      final score = (explained, explainsNewest, day);
      if (_scoreBeats(score, bestScore)) {
        bestScore = score;
        bestDay = day;
      }
    }
    return bestDay;
  }

  bool _scoreBeats((int, int, int) a, (int, int, int) b) {
    if (a.$1 != b.$1) return a.$1 > b.$1;
    if (a.$2 != b.$2) return a.$2 > b.$2;
    return a.$3 > b.$3;
  }

  bool _isCovered(SubscriptionCandidate c, List<_RuleView> rules) {
    final name = c.key.startsWith('cat:')
        ? ''
        : c.key.substring(c.key.indexOf(':') + 1);
    for (final rule in rules) {
      if (name.isNotEmpty && rule.names.contains(name)) return true;
      // Same category and price band stands in for a name only when one side
      // has none: two named rules for different merchants are different
      // subscriptions even at the same price.
      final bothNamed = name.isNotEmpty && rule.names.isNotEmpty;
      if (!bothNamed &&
          rule.rule.categoryId == c.categoryId &&
          (c.amountPaise - rule.rule.amountPaise).abs() * _amountBandDivisor <=
              rule.rule.amountPaise) {
        return true;
      }
    }
    return false;
  }

  static String? _latestText(
    List<Transaction> occ,
    String? Function(Transaction) pick,
  ) {
    for (final t in occ.reversed) {
      final text = pick(t)?.trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }

  /// Most common value; ties go to the one seen most recently. Null when empty.
  static T? _mode<T>(List<T> values) {
    if (values.isEmpty) return null;
    final counts = <T, int>{};
    for (final v in values) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
    T? best;
    var bestCount = 0;
    for (final v in values.reversed) {
      final count = counts[v]!;
      if (count > bestCount) {
        best = v;
        bestCount = count;
      }
    }
    return best;
  }

  static int _median(List<int> values) {
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : ((sorted[mid - 1] + sorted[mid]) / 2).round();
  }

  /// Whole days since 1970 for the calendar date of [d], DST-proof.
  static int _dayNumber(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day).difference(_epoch).inDays;

  static final _epoch = DateTime.utc(1970);

  /// [year]-[month]-[day] at midnight with [day] pulled back to the last day
  /// of a short month, and an out-of-range [month] rolled across the year.
  static DateTime _clampedDate(int year, int month, int day) {
    final last = daysInMonth(year, month);
    return DateTime(year, month, day > last ? last : day);
  }
}

class _Series {
  final List<Transaction> occurrences;
  final int regularGaps;
  final int gapCount;

  const _Series({
    required this.occurrences,
    required this.regularGaps,
    required this.gapCount,
  });

  bool beats(_Series other) {
    if (occurrences.length != other.occurrences.length) {
      return occurrences.length > other.occurrences.length;
    }
    final a = occurrences.last.occurredAt;
    final b = other.occurrences.last.occurredAt;
    if (a != b) return a.isAfter(b);
    return occurrences.last.amountPaise < other.occurrences.last.amountPaise;
  }
}

/// A rule with its names normalised once, for coverage checks.
class _RuleView {
  final RecurringRule rule;
  final Set<String> names;

  _RuleView(this.rule)
    : names = {
        normalizeSubscriptionName(rule.payee),
        normalizeSubscriptionName(rule.note),
      }..remove('');
}
