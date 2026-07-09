import 'package:flutter/material.dart';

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

/// `paise` -> whole rupees with Indian digit grouping (2-2-3 from the
/// right), e.g. 4238000 paise -> "₹42,380", and 123456700 paise ->
/// "₹12,34,567". No decimals: the app only ever enters/display whole
/// rupees.
String formatRupees(int paise) {
  final rupees = (paise / 100).round().abs();
  return '₹${_groupIndian(rupees)}';
}

/// Same as [formatRupees] but with an explicit sign, for transaction rows
/// where expenses show "−₹480" and income shows "+₹95,000".
String formatSignedRupees(int paise, {required bool isIncome}) {
  final sign = isIncome ? '+' : '−'; // U+2212 minus sign, not a hyphen.
  return '$sign${formatRupees(paise)}';
}

/// Abbreviated form for tight spaces (budget ring, safe/day, donut center):
/// under ₹1,000 shows the full amount, then "k" (thousands) and "L" (lakhs)
/// with one decimal place, e.g. "₹480", "₹1.9k", "₹42.4k", "₹12.3L".
String formatRupeesCompact(int paise) {
  final rupees = (paise / 100).round().abs();
  if (rupees < 1000) return '₹$rupees';
  if (rupees < 100000) {
    return '₹${_trimTrailingZero(rupees / 1000)}k';
  }
  return '₹${_trimTrailingZero(rupees / 100000)}L';
}

String _trimTrailingZero(double value) {
  final fixed = value.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}

String _groupIndian(int n) {
  final digits = n.toString();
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

/// Day-group header for the Transactions list, e.g. "Wed, 9 July".
String formatDayHeader(DateTime date) {
  final weekday = _weekdaysShort[date.weekday - 1];
  return '$weekday, ${date.day} ${_monthsFull[date.month - 1]}';
}

/// Relative timestamp for Home's recent-activity row: time-of-day for
/// today, "Yesterday" for the prior calendar day, else a short date.
String formatRelativeTime(DateTime dt, {DateTime? now}) {
  final today = now ?? DateTime.now();
  if (_isSameDay(dt, today)) return formatTimeOfDay(dt);
  return formatDayLabel(dt, now: today);
}

/// "Today" / "Yesterday" / a short date ("9 Jul"), with no time component -
/// used by the Add screen's date row ("Today, 7:40 PM") alongside
/// [formatTimeOfDay].
String formatDayLabel(DateTime dt, {DateTime? now}) {
  final today = now ?? DateTime.now();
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
