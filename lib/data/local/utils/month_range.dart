/// The `[start, endExclusive)` window covering a whole calendar month.
///
/// Shared by any repository query that filters/aggregates by month so the
/// boundary logic (including December → next January rollover) lives in
/// exactly one place.
({DateTime start, DateTime endExclusive}) monthRange(int year, int month) {
  final start = DateTime(year, month);
  final endExclusive = DateTime(year, month + 1);
  return (start: start, endExclusive: endExclusive);
}
