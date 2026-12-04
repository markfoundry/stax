import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/type.dart';
import '../../utils/formatters.dart';
import '../../widgets/choice_pill.dart';
import '../../widgets/pressable_scale.dart';

/// The date row's chips are squarer and shorter than the app's other pills:
/// a 12dp corner and a 36dp pill, still inside a 48dp tap area.
const double _chipRadius = 12;
const double _chipHeight = 36;

/// When the entry happened: Today and Yesterday chips, a calendar chip (just
/// the glyph until another date is picked, then that date), and the time of
/// day as a small pill. Sized so all four share one line on a phone. Each only
/// reports a tap; the screen decides what the new date and time are.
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

    final customDate = !(isToday || isYesterday);

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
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
          // Just the glyph until a date is picked: the chip is a calendar
          // button first, and the room goes to keeping the time on this line.
          label: customDate ? pickedLabel : null,
          semanticLabel: customDate ? 'Pick date, $pickedLabel' : 'Pick date',
          icon: Icons.calendar_today_outlined,
          selected: customDate,
          onTap: onPickDate,
        ),
        _TimePill(
          key: const ValueKey('add-time-chip'),
          label: formatTimeOfDay(value),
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
  /// Null for the glyph-only calendar chip.
  final String? label;
  final String? semanticLabel;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _DateChip({
    super.key,
    required this.selected,
    required this.onTap,
    this.label,
    this.semanticLabel,
    this.icon,
  }) : assert(label != null || semanticLabel != null);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // No tick here: the fill, border and brand text say "chosen", and a tick
    // that comes and goes would shift the chips along the line.
    return ChoicePill(
      selected: selected,
      semanticLabel: semanticLabel ?? label!,
      onTap: onTap,
      radius: _chipRadius,
      height: _chipHeight,
      padding: EdgeInsets.symmetric(horizontal: label == null ? 12 : 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 16, color: selected ? colors.brand : colors.ink3),
          if (icon != null && label != null) const SizedBox(width: 6),
          if (label != null)
            Text(
              label!,
              style: AppType.secondary.copyWith(
                color: selected ? colors.brand : colors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

/// The time of day: a small filled pill, not a bordered chip, so it reads as
/// a detail of the date and not a fourth choice. Still a 48dp-high target.
class _TimePill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _TimePill({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_chipRadius),
    );
    return Semantics(
      button: true,
      label: 'Time, $label',
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(
        child: TapAreaPad(
          onTap: onTap,
          child: Material(
            color: colors.card2,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: _chipHeight,
                  minWidth: 48,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      style: AppType.secondary.copyWith(
                        color: colors.ink2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
