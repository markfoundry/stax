import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/formatters.dart';
import '../../widgets/pressable_scale.dart';

/// When the entry happened, as chips: Today, Yesterday and Pick date (which
/// shows the date once one is picked), plus the time of day as a chip of its
/// own. Each only reports a tap; the screen decides what the new date and
/// time are.
class DateTimeChips extends StatelessWidget {
  /// The date and time on the entry.
  final DateTime value;

  /// The moment "Today" is measured from.
  final DateTime now;
  final VoidCallback onToday;
  final VoidCallback onYesterday;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;

  const DateTimeChips({
    super.key,
    required this.value,
    required this.now,
    required this.onToday,
    required this.onYesterday,
    required this.onPickDate,
    required this.onPickTime,
  });

  @override
  Widget build(BuildContext context) {
    final isToday = isSameCalendarDay(value, now);
    final isYesterday = isSameCalendarDay(value, dayBefore(now));
    final pickedLabel = formatDayLabel(value, now: now);

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        _DateChip(
          key: const ValueKey('add-date-chip-today'),
          label: 'Today',
          selected: isToday,
          onTap: onToday,
        ),
        _DateChip(
          key: const ValueKey('add-date-chip-yesterday'),
          label: 'Yesterday',
          selected: isYesterday,
          onTap: onYesterday,
        ),
        _DateChip(
          key: const ValueKey('add-date-chip-pick'),
          label: isToday || isYesterday ? 'Pick date' : pickedLabel,
          semanticLabel: isToday || isYesterday
              ? 'Pick date'
              : 'Pick date, $pickedLabel',
          icon: Icons.calendar_today_outlined,
          selected: !(isToday || isYesterday),
          onTap: onPickDate,
        ),
        _DateChip(
          key: const ValueKey('add-time-chip'),
          label: formatTimeOfDay(value),
          semanticLabel: 'Time, ${formatTimeOfDay(value)}',
          icon: Icons.schedule,
          selected: false,
          onTap: onPickTime,
        ),
      ],
    );
  }
}

/// Whether [a] and [b] fall on the same calendar day (local time).
bool isSameCalendarDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The calendar day before [date], midnight. Built from the date's parts, so
/// a daylight-saving change never shifts it by an hour into the wrong day.
DateTime dayBefore(DateTime date) =>
    DateTime(date.year, date.month, date.day - 1);

class _DateChip extends StatelessWidget {
  final String label;
  final String? semanticLabel;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _DateChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = StadiumBorder(
      side: BorderSide(
        color: selected ? colors.brand : colors.line,
        width: selected ? 1.5 : 1,
      ),
    );
    void press() {
      Haptics.selection();
      onTap();
    }

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel ?? label,
      onTap: press,
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: selected ? colors.brandSoft : colors.card,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: press,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        size: 16,
                        color: selected ? colors.brand : colors.ink3,
                      ),
                      const SizedBox(width: 6),
                    ] else if (selected) ...[
                      Icon(Icons.check, size: 16, color: colors.brand),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: AppType.secondary.copyWith(
                        color: selected ? colors.brand : colors.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
