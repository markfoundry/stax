/// A specific (year, month). Dart records get structural `==`/`hashCode`
/// for free, which is exactly what Riverpod's `.family` needs to cache and
/// dedupe provider instances by value.
typedef MonthKey = ({int year, int month});

/// Negative when [a] is earlier than [b], zero when equal, positive when later.
int compareMonths(MonthKey a, MonthKey b) =>
    (a.year * 12 + a.month) - (b.year * 12 + b.month);

/// [month] moved by [delta] calendar months (negative = earlier), rolling
/// over the year in both directions.
MonthKey shiftMonth(MonthKey month, int delta) {
  final index = month.year * 12 + (month.month - 1) + delta;
  return (year: index ~/ 12, month: index % 12 + 1);
}

/// True when [month] is strictly before [current].
bool isPastMonth(MonthKey month, MonthKey current) =>
    compareMonths(month, current) < 0;

/// The months the user may browse: [min] to [max], both inclusive.
typedef MonthBounds = ({MonthKey min, MonthKey max});

/// From the month of the earliest transaction up to the current month. With
/// no transactions (or a first one dated in the future) the only month is
/// the current one, so there is nothing to page back to.
MonthBounds monthBounds({
  required MonthKey? earliest,
  required MonthKey current,
}) {
  final min = earliest != null && compareMonths(earliest, current) < 0
      ? earliest
      : current;
  return (min: min, max: current);
}

/// [month] pulled into [bounds].
MonthKey clampToBounds(MonthKey month, MonthBounds bounds) {
  if (compareMonths(month, bounds.min) < 0) return bounds.min;
  if (compareMonths(month, bounds.max) > 0) return bounds.max;
  return month;
}
