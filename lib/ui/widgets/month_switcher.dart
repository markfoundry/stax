import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/transaction_providers.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../theme/type.dart';
import '../utils/formatters.dart';

/// Previous / month label / next for the month Home, Insights and Budgets
/// share ([selectedMonthProvider]). The label opens a compact month sheet;
/// "This month" appears while a past month is shown. Paging stops at the
/// month of the oldest transaction and at the current month.
///
/// [trailing] sits after the controls on the same line (it wraps under them
/// when there is no room). With [enabled] off the controls are dimmed and
/// ignore touches, for a screen that is not showing one month right now.
class MonthSwitcher extends ConsumerWidget {
  const MonthSwitcher({
    super.key,
    this.padding = EdgeInsets.zero,
    this.trailing,
    this.enabled = true,
  });

  final EdgeInsetsGeometry padding;
  final Widget? trailing;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedMonthProvider);
    final bounds = ref.watch(monthBoundsProvider);
    final notifier = ref.read(selectedMonthProvider.notifier);
    final canGoBack = compareMonths(selected, bounds.min) > 0;
    // The upper bound is the current month, so "can go forward" is also
    // "is showing a past month".
    final isPast = compareMonths(selected, bounds.max) < 0;
    final showThisMonth = isPast && enabled;
    final label = formatMonthLabel(
      selected.year,
      selected.month,
      currentYear: bounds.max.year,
    );

    void page(int delta) {
      Haptics.selection();
      notifier.shift(delta);
    }

    // A Wrap, not a Row: with large text the "This month" pill drops to its
    // own line instead of squeezing the month name to nothing.
    return Padding(
      padding: padding,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          _Dimmed(
            dimmed: !enabled,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ChevronButton(
                  key: const ValueKey('month-switcher-prev'),
                  icon: Icons.chevron_left_rounded,
                  label: 'Previous month',
                  onPressed: canGoBack ? () => page(-1) : null,
                ),
                Flexible(
                  child: _MonthLabel(
                    text: label,
                    onTap: () => showMonthSheet(context),
                  ),
                ),
                _ChevronButton(
                  key: const ValueKey('month-switcher-next'),
                  icon: Icons.chevron_right_rounded,
                  label: 'Next month',
                  onPressed: isPast ? () => page(1) : null,
                ),
              ],
            ),
          ),
          if (showThisMonth)
            _ThisMonthButton(onPressed: notifier.jumpToCurrent),
          ?trailing,
        ],
      ),
    );
  }
}

/// Dims [child] and hides it from touches and screen readers while [dimmed].
class _Dimmed extends StatelessWidget {
  const _Dimmed({required this.dimmed, required this.child});

  final bool dimmed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!dimmed) return child;
    return ExcludeSemantics(
      child: IgnorePointer(child: Opacity(opacity: 0.4, child: child)),
    );
  }
}

class _ChevronButton extends StatelessWidget {
  const _ChevronButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon),
        iconSize: 26,
        color: colors.ink2,
        disabledColor: colors.ink3.withValues(alpha: 0.4),
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    );
  }
}

class _MonthLabel extends StatelessWidget {
  const _MonthLabel({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: 'Select month',
      value: text,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: const ValueKey('month-switcher-label'),
        borderRadius: BorderRadius.circular(AppRadius.control),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.only(left: 8, right: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.headline.copyWith(color: colors.ink),
                  ),
                ),
                Icon(Icons.expand_more_rounded, size: 20, color: colors.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThisMonthButton extends StatelessWidget {
  const _ThisMonthButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TextButton(
      key: const ValueKey('month-switcher-this-month'),
      onPressed: () {
        Haptics.selection();
        onPressed();
      },
      style: TextButton.styleFrom(
        foregroundColor: colors.brand,
        backgroundColor: colors.brandSoft,
        shape: const StadiumBorder(),
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      child: Text(
        'This month',
        maxLines: 1,
        style: AppType.secondary.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// The compact month picker: a year stepper over a 4x3 grid of months. Months
/// outside the browsable range are shown but disabled.
Future<void> showMonthSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (_) => const _MonthSheet(),
);

class _MonthSheet extends ConsumerStatefulWidget {
  const _MonthSheet();

  @override
  ConsumerState<_MonthSheet> createState() => _MonthSheetState();
}

class _MonthSheetState extends ConsumerState<_MonthSheet> {
  late int _year = ref.read(selectedMonthProvider).year;

  void _pick(MonthKey month) {
    Haptics.selection();
    ref.read(selectedMonthProvider.notifier).select(month);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selected = ref.watch(selectedMonthProvider);
    final bounds = ref.watch(monthBoundsProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Select month',
              style: AppType.headline.copyWith(color: colors.ink),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _ChevronButton(
                  key: const ValueKey('month-sheet-prev-year'),
                  icon: Icons.chevron_left_rounded,
                  label: 'Previous year',
                  onPressed: _year > bounds.min.year
                      ? () => setState(() => _year--)
                      : null,
                ),
                SizedBox(
                  width: 88,
                  child: Text(
                    '$_year',
                    textAlign: TextAlign.center,
                    style: AppType.headline.copyWith(color: colors.ink),
                  ),
                ),
                _ChevronButton(
                  key: const ValueKey('month-sheet-next-year'),
                  icon: Icons.chevron_right_rounded,
                  label: 'Next year',
                  onPressed: _year < bounds.max.year
                      ? () => setState(() => _year++)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 4),
            GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisExtent: 48,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              children: [
                for (var m = 1; m <= 12; m++)
                  _MonthCell(
                    key: ValueKey('month-sheet-$_year-$m'),
                    month: (year: _year, month: m),
                    selected: selected,
                    bounds: bounds,
                    onPick: _pick,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    super.key,
    required this.month,
    required this.selected,
    required this.bounds,
    required this.onPick,
  });

  final MonthKey month;
  final MonthKey selected;
  final MonthBounds bounds;
  final ValueChanged<MonthKey> onPick;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled =
        compareMonths(month, bounds.min) >= 0 &&
        compareMonths(month, bounds.max) <= 0;
    final isSelected = month == selected;
    final isCurrent = month == bounds.max;
    final radius = BorderRadius.circular(AppRadius.control);
    final foreground = isSelected
        ? colors.brandOn
        : enabled
        ? colors.ink
        : colors.ink3.withValues(alpha: 0.5);
    void pick() => onPick(month);

    return Semantics(
      button: true,
      enabled: enabled,
      selected: isSelected,
      label: '${monthFullName(month.month)} ${month.year}',
      excludeSemantics: true,
      onTap: enabled ? pick : null,
      child: Material(
        color: isSelected ? colors.brand : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: isCurrent && !isSelected
              ? BorderSide(color: colors.brand)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: enabled ? pick : null,
          child: Center(
            child: Text(
              monthShortName(month.month),
              style: AppType.secondary.copyWith(
                color: foreground,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
