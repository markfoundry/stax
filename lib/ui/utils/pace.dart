import 'dart:math' as math;

import 'package:flutter/foundation.dart';

enum PaceState { under, ahead, over }

/// How a month's spend sits against its budget and the calendar.
/// Amounts are minor units. Calendar fields are null outside the current
/// month, so the ring only shows a pace tick for the month being lived.
@immutable
class Pace {
  final int left;
  final double used;
  final PaceState state;

  /// Fraction of the month elapsed, 0..1.
  final double? elapsed;

  /// Days left including today.
  final int? daysLeft;

  /// What can be spent per remaining day without passing the budget.
  final int? perDay;

  /// Distance from an even pace in percentage points of the budget:
  /// positive = under pace, negative = ahead of it.
  final int? points;

  const Pace({
    required this.left,
    required this.used,
    required this.state,
    this.elapsed,
    this.daysLeft,
    this.perDay,
    this.points,
  });
}

/// [budget] must be > 0; callers render a no-budget state instead.
Pace computePace({
  required int spent,
  required int budget,
  required int year,
  required int month,
  required DateTime now,
}) {
  assert(budget > 0);
  final left = budget - spent;
  final used = spent / budget;
  final isCurrent = now.year == year && now.month == month;
  if (!isCurrent) {
    return Pace(
      left: left,
      used: used,
      state: left < 0 ? PaceState.over : PaceState.under,
    );
  }

  final start = DateTime(year, month);
  final end = DateTime(year, month + 1);
  final elapsed =
      now.difference(start).inSeconds / end.difference(start).inSeconds;
  // Calendar day count, not end minus 24h: a 23h DST day would undercount.
  final daysLeft = DateTime(year, month + 1, 0).day - now.day + 1;
  final points = ((elapsed - used) * 100).round();
  return Pace(
    left: left,
    used: used,
    state: left < 0
        ? PaceState.over
        : points < 0
        ? PaceState.ahead
        : PaceState.under,
    elapsed: elapsed,
    daysLeft: daysLeft,
    perDay: left > 0 ? left ~/ math.max(1, daysLeft) : 0,
    points: points,
  );
}
