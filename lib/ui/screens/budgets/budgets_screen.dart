import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/utils/money_parse.dart';

import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../../utils/clock.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../utils/month_summary.dart';
import '../../utils/spoken_amount.dart';
import '../../widgets/budget_ring.dart';
import '../../widgets/month_switcher.dart';
import '../../widgets/pressable_scale.dart';
import '../../widgets/progress_bar.dart';
import 'suggest_budgets_sheet.dart';

/// Budgets: an overall indigo ring (spent vs the overall monthly budget),
/// per-category bars in category colors (shifting amber >=80% used, red
/// over), and an add/edit flow backed directly by [BudgetRepository].
class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final month = ref.watch(selectedMonthProvider);
    final isPast = ref.watch(selectedMonthIsPastProvider);
    final budgetsAsync = ref.watch(budgetVsSpentForMonthProvider(month));
    final categoriesAsync = ref.watch(categoriesProvider);
    final currency = ref.watch(activeCurrencyProvider);
    ref.watch(todayProvider); // "days to go" moves at midnight

    final firstLoad =
        (budgetsAsync.isLoading && !budgetsAsync.hasValue) ||
        (categoriesAsync.isLoading && !categoriesAsync.hasValue);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Budgets'),
      ),
      // Not the bottom: the nav bar's glass sits over the scroll end.
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const MonthSwitcher(padding: EdgeInsets.symmetric(horizontal: 8)),
            Expanded(
              child: firstLoad
                  ? const Center(child: CircularProgressIndicator())
                  : budgetsAsync.hasError
                  ? Center(
                      child: Text(
                        'Could not load budgets',
                        style: TextStyle(color: colors.crit),
                      ),
                    )
                  : _BudgetsBody(
                      month: month,
                      isPast: isPast,
                      budgets: budgetsAsync.value ?? const <BudgetVsSpent>[],
                      categories: categoriesAsync.value ?? const <Category>[],
                      currency: currency,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Suggest budgets" shows while there are fewer category budgets than this.
const _suggestBelow = 3;

class _BudgetsBody extends StatelessWidget {
  final MonthKey month;

  /// A finished month: shown as a summary, and read-only, because a budget
  /// is set "from this month on" and would also change every later month
  /// that carries it.
  final bool isPast;
  final List<BudgetVsSpent> budgets;
  final List<Category> categories;
  final Currency currency;

  const _BudgetsBody({
    required this.month,
    required this.isPast,
    required this.budgets,
    required this.categories,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    BudgetVsSpent? overall;
    final perCategory = <BudgetVsSpent>[];
    for (final b in budgets) {
      if (b.categoryId == null) {
        overall = b;
      } else {
        perCategory.add(b);
      }
    }
    // Closest-to-limit first, so the budgets that need attention surface at
    // the top rather than whatever order the repo happened to return.
    perCategory.sort((a, b) {
      final fa = a.budgetedPaise > 0 ? a.spentPaise / a.budgetedPaise : 0.0;
      final fb = b.budgetedPaise > 0 ? b.spentPaise / b.budgetedPaise : 0.0;
      return fb.compareTo(fa);
    });

    final categoriesById = {for (final c in categories) c.id: c};
    final budgetedCategoryIds = perCategory.map((b) => b.categoryId).toSet();
    // Income-kind categories are excluded: budgetVsSpentForMonth only ever
    // sums expense transactions, so a budget on a pure-income category
    // could never register any spend - offering it here would be a dead end.
    final pickableCategories = categories
        .where(
          (c) =>
              c.kind != CategoryKind.income &&
              !budgetedCategoryIds.contains(c.id),
        )
        .toList();
    final overallPickable = overall == null;
    final canAddMore = overallPickable || pickableCategories.isNotEmpty;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        _OverallBudgetCard(
          month: month,
          isPast: isPast,
          overall: overall,
          currency: currency,
          onTap: isPast
              ? null
              : () => _openBudgetSheet(
                  context,
                  month: month,
                  editing: overall,
                  lockToOverall: true,
                ),
        ),
        const _SectionHeader(title: 'By category'),
        if (perCategory.isEmpty)
          _Card(
            child: Column(
              children: [
                SizedBox(
                  height: 48,
                  child: Center(
                    child: Text(
                      'No category budgets yet',
                      style: TextStyle(
                        color: colors.ink3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                // Suggestions write budgets for the viewed month, and a
                // finished month is read-only.
                if (!isPast)
                  _SuggestBudgetsTile(
                    onTap: () => showSuggestBudgetsSheet(context, month: month),
                  ),
              ],
            ),
          )
        else ...[
          _Card(
            child: Column(
              children: [
                for (var i = 0; i < perCategory.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                    child: _CategoryBudgetRow(
                      budget: perCategory[i],
                      category: categoriesById[perCategory[i].categoryId],
                      currency: currency,
                      isPast: isPast,
                      onTap: isPast
                          ? null
                          : () => _openBudgetSheet(
                              context,
                              month: month,
                              editing: perCategory[i],
                              pickableCategories: pickableCategories,
                              overallPickable: overallPickable,
                            ),
                    ),
                  ),
              ],
            ),
          ),
          // A budget or two leaves the screen mostly empty: offer the rest.
          if (!isPast && perCategory.length < _suggestBelow) ...[
            const SizedBox(height: 10),
            _SuggestBudgetsTile(
              onTap: () => showSuggestBudgetsSheet(context, month: month),
            ),
          ],
        ],
        const SizedBox(height: 12),
        if (isPast)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              '${monthFullName(month.month)} is over, so its budgets are '
              'read-only. Go to this month to change them.',
              textAlign: TextAlign.center,
              style: AppType.caption.copyWith(color: colors.ink3),
            ),
          )
        else
          _AddBudgetButton(
            enabled: canAddMore,
            onTap: canAddMore
                ? () => _openBudgetSheet(
                    context,
                    month: month,
                    editing: null,
                    pickableCategories: pickableCategories,
                    overallPickable: overallPickable,
                  )
                : null,
          ),
      ],
    );
  }
}

void _openBudgetSheet(
  BuildContext context, {
  required MonthKey month,
  required BudgetVsSpent? editing,
  List<Category> pickableCategories = const [],
  bool overallPickable = false,
  bool lockToOverall = false,
}) {
  // Budgets apply from the chosen month onward, so a closed month's budget
  // can't be edited without also changing the months after it.
  final container = ProviderScope.containerOf(context, listen: false);
  if (isPastMonth(month, container.read(currentMonthProvider))) return;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => BudgetFormSheet(
      month: month,
      editing: editing,
      pickableCategories: pickableCategories,
      overallPickable: overallPickable,
      lockToOverall: lockToOverall,
    ),
  );
}

class _OverallBudgetCard extends StatelessWidget {
  final MonthKey month;
  final bool isPast;
  final BudgetVsSpent? overall;
  final Currency currency;
  final VoidCallback? onTap;

  const _OverallBudgetCard({
    required this.month,
    required this.isPast,
    required this.overall,
    required this.currency,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final budgetAmount = overall?.budgetedPaise ?? 0;
    final hasBudget = budgetAmount > 0;

    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          // With a budget set, the labelled Edit button is the control for
          // assistive tech; tapping the card is a bonus for everyone else.
          excludeFromSemantics: hasBudget,
          child: _Card(
            child: hasBudget
                ? _OverallBudgetContent(
                    month: month,
                    isPast: isPast,
                    overall: overall!,
                    currency: currency,
                    onEdit: onTap,
                  )
                : _NoOverallBudget(isPast: isPast, month: month),
          ),
        ),
      ),
    );
  }
}

class _NoOverallBudget extends StatelessWidget {
  final bool isPast;
  final MonthKey month;

  const _NoOverallBudget({required this.isPast, required this.month});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.dataTrack,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.donut_large_outlined,
              color: colors.data,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isPast
                      ? 'No overall budget in ${monthFullName(month.month)}'
                      : 'No overall budget yet',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isPast
                      ? 'Past months are read-only'
                      : 'Set a monthly cap to track total spend',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.ink3,
                  ),
                ),
              ],
            ),
          ),
          if (!isPast) Icon(Icons.chevron_right, color: colors.ink3),
        ],
      ),
    );
  }
}

class _OverallBudgetContent extends StatelessWidget {
  final MonthKey month;
  final bool isPast;
  final BudgetVsSpent overall;
  final Currency currency;
  final VoidCallback? onEdit;

  const _OverallBudgetContent({
    required this.month,
    required this.isPast,
    required this.overall,
    required this.currency,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final budgetAmount = overall.budgetedPaise;
    final spent = overall.spentPaise;
    final progress = (spent / budgetAmount).clamp(0.0, 1.0);
    final isOver = overall.isOverBudget;

    if (isPast) {
      return _PastOverallContent(
        month: month,
        overall: overall,
        currency: currency,
      );
    }

    final now = appNow();
    final isCurrentMonth = month.year == now.year && month.month == now.month;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final daysLeft = isCurrentMonth ? (daysInMonth - now.day + 1) : daysInMonth;

    final isWarn = !isOver && progress >= 0.8;
    final ringColor = isOver
        ? colors.crit
        : (isWarn ? colors.warn : colors.data);
    final budgetLabel = formatRupeesCompact(budgetAmount, currency: currency);
    final days = '$daysLeft day${daysLeft == 1 ? '' : 's'} to go';
    final (IconData stateIcon, String stateText, Color stateColor) = isOver
        ? (Icons.error_outline_rounded, 'Budget used up', colors.crit)
        : isWarn
        ? (
            Icons.trending_up_rounded,
            isCurrentMonth ? 'Close to the limit, $days' : 'Close to the limit',
            colors.warn,
          )
        : (
            Icons.check_circle_outline_rounded,
            isCurrentMonth ? 'On track, $days' : 'On track',
            colors.goodInk,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Overall budget',
                style: AppType.caption.copyWith(color: colors.ink3),
              ),
            ),
            if (onEdit case final edit?) _EditButton(onTap: edit),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress),
              duration: Motion.of(context, Motion.sweep),
              curve: Motion.sweepCurve,
              builder: (context, shown, center) => RepaintBoundary(
                child: BudgetRing(
                  size: 112,
                  strokeWidth: 12,
                  progress: shown,
                  trackColor: colors.dataTrack,
                  progressColor: ringColor,
                  dotColor: colors.brand,
                  haloColor: colors.card,
                  center: center!,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(spent * 100 / budgetAmount).round()}%',
                    style: tabularFigures(
                      AppType.section.copyWith(
                        color: isOver ? colors.crit : colors.ink,
                      ),
                    ),
                  ),
                  Text(
                    'used',
                    style: AppType.caption.copyWith(color: colors.ink3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      isOver
                          ? '${formatRupees(spent - budgetAmount, currency: currency)} over'
                          : formatRupees(
                              budgetAmount - spent,
                              currency: currency,
                            ),
                      maxLines: 1,
                      style: tabularFigures(
                        AppType.section.copyWith(
                          color: isOver ? colors.crit : colors.ink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isOver
                        ? 'past the $budgetLabel budget'
                        : 'left of $budgetLabel',
                    style: AppType.secondary.copyWith(color: colors.ink2),
                  ),
                  const SizedBox(height: 8),
                  _StateLine(
                    icon: stateIcon,
                    text: stateText,
                    color: stateColor,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The overall budget's "Edit" control: icon plus word, in a 48dp target.
class _EditButton extends StatelessWidget {
  final VoidCallback onTap;

  const _EditButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      button: true,
      label: 'Edit overall budget',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: const ValueKey('budgets-overall-edit-btn'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.edit_outlined, size: 16, color: colors.brand),
                  const SizedBox(width: 6),
                  Text(
                    'Edit',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.brand,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The way into the Suggest budgets sheet, shown while the screen is sparse.
class _SuggestBudgetsTile extends StatelessWidget {
  final VoidCallback onTap;

  const _SuggestBudgetsTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      button: true,
      label: 'Suggest budgets from your recent spending',
      excludeSemantics: true,
      onTap: onTap,
      child: PressableScale(
        child: Material(
          color: colors.card2,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: const ValueKey('budgets-suggest-btn'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 20, color: colors.brand),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Suggest budgets',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: colors.ink,
                            ),
                          ),
                          Text(
                            'Based on your recent spending',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.ink3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: colors.ink3),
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

/// The overall card for a finished month: what was spent against the budget
/// and how it ended, with no "left", "days to go" or pace wording.
class _PastOverallContent extends StatelessWidget {
  final MonthKey month;
  final BudgetVsSpent overall;
  final Currency currency;

  const _PastOverallContent({
    required this.month,
    required this.overall,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final summary = PastMonthSummary(
      spent: overall.spentPaise,
      budget: overall.budgetedPaise,
    );
    final progress = summary.used.clamp(0.0, 1.0);
    final isOver = summary.outcome == MonthOutcome.over;
    final ringColor = isOver ? colors.crit : colors.data;
    final (
      IconData stateIcon,
      String stateText,
      Color stateColor,
    ) = switch (summary.outcome) {
      MonthOutcome.over => (
        Icons.error_outline_rounded,
        'Over by ${formatRupees(summary.margin, currency: currency)}',
        colors.crit,
      ),
      MonthOutcome.onBudget => (
        Icons.check_circle_outline_rounded,
        'On budget',
        colors.goodInk,
      ),
      _ => (
        Icons.check_circle_outline_rounded,
        'Under by ${formatRupees(summary.margin, currency: currency)}',
        colors.goodInk,
      ),
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: progress),
          duration: Motion.of(context, Motion.sweep),
          curve: Motion.sweepCurve,
          builder: (context, shown, center) => RepaintBoundary(
            child: BudgetRing(
              size: 112,
              strokeWidth: 12,
              progress: shown,
              trackColor: colors.dataTrack,
              progressColor: ringColor,
              dotColor: colors.brand,
              haloColor: colors.card,
              center: center!,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${(summary.used * 100).round()}%',
                style: tabularFigures(
                  AppType.section.copyWith(
                    color: isOver ? colors.crit : colors.ink,
                  ),
                ),
              ),
              Text('used', style: AppType.caption.copyWith(color: colors.ink3)),
            ],
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Spent in ${monthFullName(month.month)}',
                style: AppType.secondary.copyWith(color: colors.ink2),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatRupees(summary.spent, currency: currency),
                  maxLines: 1,
                  style: tabularFigures(
                    AppType.section.copyWith(color: colors.ink),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'of ${formatRupees(summary.budget, currency: currency)} budget',
                style: AppType.secondary.copyWith(color: colors.ink2),
              ),
              const SizedBox(height: 8),
              _StateLine(icon: stateIcon, text: stateText, color: stateColor),
            ],
          ),
        ),
      ],
    );
  }
}

/// A state is always an icon plus words, never color alone.
class _StateLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _StateLine({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text, style: AppType.caption.copyWith(color: color)),
        ),
      ],
    );
  }
}

class _CategoryBudgetRow extends StatelessWidget {
  final BudgetVsSpent budget;
  final Category? category;
  final Currency currency;

  /// A finished month: "left" and "watch it" only make sense while the
  /// month is still being spent.
  final bool isPast;
  final VoidCallback? onTap;

  const _CategoryBudgetRow({
    required this.budget,
    required this.category,
    required this.currency,
    this.isPast = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = category != null
        ? categoryVisual(category!, colors)
        : CategoryVisual(color: colors.categories.other, icon: Icons.category);
    final name = category?.name ?? budget.categoryName ?? 'Category';

    final fraction = budget.budgetedPaise > 0
        ? budget.spentPaise / budget.budgetedPaise
        : 0.0;
    final isOver = budget.isOverBudget;
    final isWarn = !isOver && fraction >= 0.8;

    final barColor = isOver
        ? colors.crit
        : (isWarn ? colors.warn : visual.color);
    final figColor = isOver ? colors.crit : colors.ink2;

    final (IconData? noteIcon, String note, Color noteColor) = isOver
        ? (
            Icons.error_outline_rounded,
            '${formatRupees(budget.spentPaise - budget.budgetedPaise, currency: currency)} over',
            colors.crit,
          )
        : isWarn
        ? (
            Icons.trending_up_rounded,
            isPast
                ? '${(fraction * 100).round()}% used'
                : '${(fraction * 100).round()}% used, watch it',
            colors.warn,
          )
        : (
            null,
            '${formatRupees(budget.remainingPaise, currency: currency)} '
                '${isPast ? 'under' : 'left'}',
            colors.ink3,
          );

    return Semantics(
      container: true,
      button: true,
      label:
          '$name budget, ${spokenAmount(budget.spentPaise, currency: currency)} '
          'spent of ${spokenAmount(budget.budgetedPaise, currency: currency)}',
      hint: 'Edit budget',
      excludeSemantics: true,
      onTap: onTap,
      child: PressableScale(
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: ValueKey('budgets-category-row-${budget.categoryId}'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: visual.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${formatRupees(budget.spentPaise, currency: currency)} / '
                      '${formatRupees(budget.budgetedPaise, currency: currency)}',
                      style: tabularFigures(
                        TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: figColor,
                        ),
                      ),
                    ),
                    // Says the row opens something.
                    Icon(Icons.chevron_right, size: 20, color: colors.ink3),
                  ],
                ),
                const SizedBox(height: 8),
                ProgressBar(
                  fraction: fraction,
                  color: barColor,
                  trackColor: colors.card2,
                ),
                const SizedBox(height: 6),
                noteIcon == null
                    ? Text(
                        note,
                        style: AppType.caption.copyWith(color: noteColor),
                      )
                    : _StateLine(icon: noteIcon, text: note, color: noteColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddBudgetButton extends StatelessWidget {
  final bool enabled;
  final VoidCallback? onTap;

  const _AddBudgetButton({required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = enabled ? colors.brand : colors.ink3;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color, width: 1.5),
          ),
          child: Center(
            child: Text(
              '+ Add a budget',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w800,
          color: context.colors.ink,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.line2),
      ),
      child: child,
    );
  }
}

/// Create (category or overall) / edit (amount only) / remove a budget for
/// [month], backed directly by [BudgetRepository].
class BudgetFormSheet extends ConsumerStatefulWidget {
  final MonthKey month;
  final BudgetVsSpent? editing;
  final List<Category> pickableCategories;
  final bool overallPickable;

  /// True when opened from the overall ring card - hides the category
  /// picker entirely and always targets the overall (categoryId null) slot,
  /// even though [editing] may be null (no overall budget exists yet).
  final bool lockToOverall;

  const BudgetFormSheet({
    super.key,
    required this.month,
    required this.editing,
    this.pickableCategories = const [],
    this.overallPickable = false,
    this.lockToOverall = false,
  });

  @override
  ConsumerState<BudgetFormSheet> createState() => _BudgetFormSheetState();
}

class _BudgetFormSheetState extends ConsumerState<BudgetFormSheet> {
  late final TextEditingController _amountController;
  int? _categoryId;
  bool _saving = false;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing != null) {
      _categoryId = editing.categoryId;
      _amountController = TextEditingController(
        // Keeps the paise: rounding here turned 1,999.50 into 2000 on save.
        text: formatAmountInput(editing.budgetedPaise),
      );
    } else {
      _categoryId = widget.lockToOverall
          ? null
          : (widget.overallPickable
                ? null
                : (widget.pickableCategories.isNotEmpty
                      ? widget.pickableCategories.first.id
                      : null));
      _amountController = TextEditingController();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    Haptics.warning();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    final amountPaise = parseMoneyToMinorUnits(_amountController.text);
    if (amountPaise == null || amountPaise <= 0) {
      _showMessage('Enter a valid amount');
      return;
    }
    final repo = ref.read(budgetRepositoryProvider);

    setState(() => _saving = true);
    try {
      // Keyed on (category, viewed month), not on the row being edited:
      // budgets carry forward, so that row may belong to an earlier month
      // and rewriting it would change what those months were measured
      // against. See BudgetRepository.setForMonth.
      await repo.setForMonth(
        categoryId: _categoryId,
        year: widget.month.year,
        month: widget.month.month,
        amountPaise: amountPaise,
      );
    } catch (_) {
      if (mounted) _showMessage('Could not save that budget');
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.success();
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(budgetRepositoryProvider)
          .removeForMonth(
            categoryId: editing.categoryId,
            year: widget.month.year,
            month: widget.month.month,
          );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.medium();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final showCategoryPicker = !_isEditing && !widget.lockToOverall;
    final editingCategoryName = _isEditing
        ? widget.editing!.categoryName
        : null;

    final String title;
    if (_isEditing) {
      title = editingCategoryName == null
          ? 'Edit overall budget'
          : 'Edit budget';
    } else {
      title = widget.lockToOverall ? 'Set overall budget' : 'Add a budget';
    }

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              if (editingCategoryName != null) ...[
                const SizedBox(height: 3),
                Text(
                  editingCategoryName,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.ink3,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              if (showCategoryPicker) ...[
                Text(
                  'CATEGORY',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: colors.ink3,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: colors.card2,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: _categoryId,
                      isExpanded: true,
                      items: [
                        if (widget.overallPickable)
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Overall (all categories)'),
                          ),
                        for (final c in widget.pickableCategories)
                          DropdownMenuItem(value: c.id, child: Text(c.name)),
                      ],
                      onChanged: (value) => setState(() => _categoryId = value),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                'AMOUNT PER MONTH',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: colors.ink3,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _amountController,
                autofocus: !_isEditing,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(amountInputPattern),
                ],
                style: tabularFigures(
                  TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
                decoration: InputDecoration(prefixText: '${currency.symbol} '),
              ),
              const SizedBox(height: 20),
              PressableScale(
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: colors.brand,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      onTap: _saving ? null : _save,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Center(
                          child: _saving
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.brandOn,
                                  ),
                                )
                              : Text(
                                  _isEditing ? 'Save changes' : 'Add budget',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: colors.brandOn,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                Center(
                  child: GestureDetector(
                    onTap: _saving ? null : _delete,
                    child: Text(
                      'Remove budget',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.crit,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
