import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../utils/clock.dart';
import '../theme/app_theme.dart';
import '../utils/currency.dart';
import '../utils/formatters.dart';
import 'pressable_scale.dart';

/// Cell fill for a spend [intensity] (0 = no spend that day, 1 = the
/// month's single highest-spend day): fades from [StaxColors.card2] into a
/// lime-to-indigo hue as intensity rises, so a quiet day stays nearly
/// invisible and a big one reads as a strong indigo block. Shared by the
/// grid cells and the legend swatches so they can't drift apart.
Color heatmapFill(double intensity, StaxColors colors) {
  if (intensity <= 0) return colors.card2;
  final hue = Color.lerp(colors.brand, colors.data, intensity)!;
  return Color.lerp(colors.card2, hue, 0.2 + 0.65 * intensity)!;
}

/// A month grid where each day cell is tinted by that day's spend relative
/// to the month's peak day, plus a low->high legend. Purely presentational -
/// month navigation and day-tap handling are the caller's job (see
/// AnalyticsScreen's `_CalendarSection`).
class CalendarHeatmap extends StatelessWidget {
  final int year;
  final int month; // 1-indexed

  /// One entry per day of [month], oldest first (index 0 = the 1st) - the
  /// exact shape TransactionRepository.dailySpendForMonth returns.
  final List<int> dailySpendPaise;
  final ValueChanged<int> onDayTap;

  /// Only used to word each cell's screen-reader label ("7 July, ₹480
  /// spent"): colour alone carries the amount on screen.
  final Currency currency;

  /// Overridable for tests; defaults to the real now.
  final DateTime? today;

  const CalendarHeatmap({
    super.key,
    required this.year,
    required this.month,
    required this.dailySpendPaise,
    required this.onDayTap,
    this.currency = defaultCurrency,
    this.today,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final now = today ?? appNow();
    final isCurrentMonth = now.year == year && now.month == month;
    // Monday-first, matching formatters.dart's weekday order.
    final leadingBlanks = DateTime(year, month, 1).weekday - 1;
    final highest = dailySpendPaise.fold<int>(0, (m, v) => math.max(m, v));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _WeekdayRow(),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          // A scroll view pads itself by the ambient MediaQuery inset, and the
          // shell's floating bar now reports its height as the bottom inset.
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
          itemCount: leadingBlanks + dailySpendPaise.length,
          itemBuilder: (context, index) {
            if (index < leadingBlanks) return const SizedBox.shrink();

            final day = index - leadingBlanks + 1;
            final spend = dailySpendPaise[day - 1];
            // sqrt compresses the scale so a modest day next to one huge
            // outlier (rent, say) still shows up as more than a sliver.
            final linear = highest > 0 ? spend / highest : 0.0;
            final intensity = spend > 0
                ? math.max(0.12, math.sqrt(linear))
                : 0.0;

            return _DayCell(
              day: day,
              intensity: intensity,
              isToday: isCurrentMonth && day == now.day,
              colors: colors,
              semanticLabel: _dayLabel(day, spend),
              onTap: () => onDayTap(day),
            );
          },
        ),
        _Legend(colors: colors),
      ],
    );
  }

  String _dayLabel(int day, int spendPaise) {
    final date = '$day ${monthFullName(month)}';
    return spendPaise > 0
        ? '$date, ${formatRupees(spendPaise, currency: currency)} spent'
        : '$date, no spending';
  }
}

class _WeekdayRow extends StatelessWidget {
  const _WeekdayRow();

  static const _labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        for (final label in _labels)
          Expanded(
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: colors.ink3,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  final int day;
  final double intensity;
  final bool isToday;
  final StaxColors colors;
  final String semanticLabel;
  final VoidCallback onTap;

  const _DayCell({
    required this.day,
    required this.intensity,
    required this.isToday,
    required this.colors,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fill = heatmapFill(intensity, colors);
    final onFill = ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
        ? Colors.white
        : colors.ink;

    return Semantics(
      button: true,
      label: isToday ? '$semanticLabel, today' : semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: PressableScale(
        key: ValueKey('heatmap-day-$day'),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(10),
                border: isToday
                    ? Border.all(color: colors.brand, width: 1.5)
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(
                '$day',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: onFill,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final StaxColors colors;

  const _Legend({required this.colors});

  // Starts at the same 0.12 floor real cells use, so the swatch shown for
  // "Low" matches the faintest a real spend-day can actually look.
  static const _steps = [0.12, 0.32, 0.55, 0.8, 1.0];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            'Low',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
          const SizedBox(width: 6),
          for (final step in _steps)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: heatmapFill(step, colors),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          const SizedBox(width: 6),
          Text(
            'High',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
        ],
      ),
    );
  }
}
