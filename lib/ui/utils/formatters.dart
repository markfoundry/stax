import 'package:flutter/material.dart';

import '../../data/local/enums.dart';
import '../../utils/clock.dart';
import 'currency.dart';

const _weekdaysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthsFull = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _monthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Full month name, 1-indexed (1 = January), matching wireframe headers
/// like "Spent in July".
String monthFullName(int month) => _monthsFull[month - 1];

/// Short month name, 1-indexed (1 = January), e.g. for the Analytics trend
/// chart's x-axis labels ("Feb", "Mar", ...).
String monthShortName(int month) => _monthsShort[month - 1];

/// The month switcher's label: "November" inside [currentYear], "November
/// 2025" in any other year, where the bare name would be ambiguous.
String formatMonthLabel(int year, int month, {required int currentYear}) =>
    year == currentYear
    ? monthFullName(month)
    : '${monthFullName(month)} $year';

/// `minorUnits` (hundredths: paise, cents, ...) -> an exact amount in
/// [currency] with its digit grouping: 4238000 -> "₹42,380" (Indian 2-2-3)
/// or "$42,380" (Western 3-3-3), and 19950 -> "₹199.50".
///
/// Never rounds. A whole amount prints without decimals; anything else
/// prints both minor digits. It used to round to whole units from one unit
/// up, so a ₹199.50 row read "₹200" and a month of such rows did not add up
/// to the total shown above them. Only [formatRupeesCompact] may round, and
/// it says so with its "k"/"L"/"M" suffix.
///
/// Every amount is stored in hundredths whatever the currency, so a
/// currency that is normally written without decimals (JPY) prints whole
/// amounts bare ("¥1,200") and still shows a stored fraction rather than
/// hiding it. Names are legacy ("rupees") from the INR-only days.
///
/// A negative [minorUnits] renders with a leading minus (an over-withdrawal
/// from a savings goal, a bad import): the display shows it, never hides it.
/// All integer maths, no double anywhere.
String formatRupees(int minorUnits, {Currency currency = defaultCurrency}) {
  final magnitude = minorUnits.abs();
  final whole = magnitude ~/ 100;
  final fraction = magnitude % 100;
  final sign = minorUnits < 0 ? '−' : ''; // U+2212 minus sign, not a hyphen.
  final grouped = groupDigits(whole.toString(), currency.grouping);
  final decimals = fraction == 0
      ? ''
      : '.${fraction.toString().padLeft(2, '0')}';
  return '$sign${currency.symbol}$grouped$decimals';
}

/// Same as [formatRupees] but with an explicit sign, for transaction rows
/// where expenses show "−₹480" and income shows "+₹95,000".
String formatSignedRupees(
  int minorUnits, {
  required bool isIncome,
  Currency currency = defaultCurrency,
}) {
  // The caller's isIncome decides the sign here, so pass the magnitude and
  // don't let formatRupees add a second one for an already-negative value.
  final sign = isIncome ? '+' : '−'; // U+2212 minus sign, not a hyphen.
  return '$sign${formatRupees(minorUnits.abs(), currency: currency)}';
}

/// [formatSignedRupees] keyed by a transaction's [type]: an expense reads
/// "−₹1,560", income "+₹95,000". Every place a single transaction's amount
/// is shown (Activity rows, Home's Recent tiles) goes through this so the
/// two never disagree about the sign.
String formatSignedAmount(
  int minorUnits,
  TransactionType type, {
  Currency currency = defaultCurrency,
}) => formatSignedRupees(
  minorUnits,
  isIncome: type == TransactionType.income,
  currency: currency,
);

/// Abbreviated form for tight spaces and charts (budget ring, safe/day,
/// donut center, trend bars): under 1,000 units it is the exact amount, as
/// [formatRupees] prints it; from there up it rounds to one decimal place of
/// "k" (thousands) and, for Indian grouping, "L" (lakhs) - or "M" (millions)
/// for Western grouping: "₹480", "₹199.50", "₹1.9k", "₹42.4k", "₹12.3L",
/// "$2.1M". The suffix is what tells the reader the number is rounded, so
/// nothing without a suffix ever is.
String formatRupeesCompact(
  int minorUnits, {
  Currency currency = defaultCurrency,
}) {
  final rounded = (minorUnits / 100).round();
  final units = rounded.abs();
  if (minorUnits.abs() < 100000) {
    return formatRupees(minorUnits, currency: currency);
  }
  // Same reasoning as formatRupees: a negative must stay visible.
  final sign = rounded < 0 ? '−' : '';
  final symbol = '$sign${currency.symbol}';

  if (currency.grouping == CurrencyGrouping.indian) {
    if (units < 100000) return '$symbol${_trimTrailingZero(units / 1000)}k';
    return '$symbol${_trimTrailingZero(units / 100000)}L';
  }
  if (units < 1000000) return '$symbol${_trimTrailingZero(units / 1000)}k';
  return '$symbol${_trimTrailingZero(units / 1000000)}M';
}

String _trimTrailingZero(double value) {
  final fixed = value.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}

/// Longest display name the name fields (onboarding, Profile) accept.
const displayNameMaxLength = 30;

/// The avatar letter for [name]: its first user-perceived character,
/// upper-cased, or null when [name] is blank. Walks grapheme clusters, not
/// UTF-16 code units, so an emoji or a letter with combining marks is never
/// cut in half (`name[0]` turned "👩‍💻 Dev" into a lone surrogate).
String? avatarInitial(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  return trimmed.characters.first.toUpperCase();
}

/// Rounds [part] as a percentage of [whole], 0 if [whole] isn't positive
/// rather than dividing by it - e.g. one category's share of this month's
/// total spend, for the Home donut and the home-screen widgets' mini-cats.
int pctOf(int part, int whole) => whole > 0 ? (part * 100 / whole).round() : 0;

/// Inverse of the `(amount * 100).round()` parse an amount-entry form does
/// on save: renders stored paise back into the plain-decimal text such a
/// field expects to prefill, e.g. 19900 -> "199", 19950 -> "199.5". Shared by
/// every form that edits a paise amount (recurring rules, savings goals, ...).
String formatAmountInput(int amountPaise) {
  final units = amountPaise / 100;
  return units == units.truncateToDouble()
      ? units.truncate().toString()
      : units.toString();
}

/// [digits] (plain 0-9, no sign) with [grouping]'s separators: Indian 2-2-3,
/// 1234567 -> "12,34,567", or Western 3-3-3, 1234567 -> "1,234,567". A string
/// in and out, so an amount being typed never goes through an int.
String groupDigits(String digits, CurrencyGrouping grouping) =>
    switch (grouping) {
      CurrencyGrouping.indian => _groupIndian(digits),
      CurrencyGrouping.western => _groupWestern(digits),
    };

String _groupIndian(String digits) {
  if (digits.length <= 3) return digits;

  final last3 = digits.substring(digits.length - 3);
  final rest = digits.substring(0, digits.length - 3);

  final groups = <String>[];
  var i = rest.length;
  while (i > 2) {
    groups.insert(0, rest.substring(i - 2, i));
    i -= 2;
  }
  if (i > 0) groups.insert(0, rest.substring(0, i));

  return '${groups.join(',')},$last3';
}

String _groupWestern(String digits) {
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// Day-group header for the Transactions list, e.g. "Wed, 9 July".
String formatDayHeader(DateTime date) {
  final weekday = _weekdaysShort[date.weekday - 1];
  return '$weekday, ${date.day} ${_monthsFull[date.month - 1]}';
}

/// Relative timestamp for Home's recent-activity row: time-of-day for
/// today, "Yesterday" for the prior calendar day, else a short date.
String formatRelativeTime(DateTime dt, {DateTime? now}) {
  final today = now ?? appNow();
  if (_isSameDay(dt, today)) return formatTimeOfDay(dt);
  return formatDayLabel(dt, now: today);
}

/// "Today" / "Yesterday" / a short date ("9 Jul"), with no time component -
/// used by the Add screen's date row ("Today, 7:40 PM") alongside
/// [formatTimeOfDay].
String formatDayLabel(DateTime dt, {DateTime? now}) {
  final today = now ?? appNow();
  if (_isSameDay(dt, today)) return 'Today';

  final yesterday = today.subtract(const Duration(days: 1));
  if (_isSameDay(dt, yesterday)) return 'Yesterday';

  return '${dt.day} ${_monthsShort[dt.month - 1]}';
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String formatTimeOfDay(DateTime dt) {
  final period = dt.hour >= 12 ? 'PM' : 'AM';
  var hour12 = dt.hour % 12;
  if (hour12 == 0) hour12 = 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  return '$hour12:$minute $period';
}

/// Applies the `tnum` OpenType feature so money never jitters between
/// proportional-width digits, matching the wireframe's `.num` class.
TextStyle tabularFigures(TextStyle? style) {
  final base = style ?? const TextStyle();
  return base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}
