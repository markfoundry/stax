import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../../../state/settings_providers.dart';
import '../../../state/settle_signal.dart';
import '../../../state/transaction_providers.dart';
import '../../../utils/clock.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../utils/greeting.dart';
import '../../utils/month_summary.dart';
import '../../utils/pace.dart';
import '../../widgets/budget_ring.dart';
import '../../widgets/category_breakdown.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/month_switcher.dart';
import '../../widgets/pressable_scale.dart';
import 'subscription_suggestions_row.dart';
import '../goals/goals_screen.dart';
import '../pending/pending_screen.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';
import 'backup_nudge_card.dart';

class HomeScreen extends ConsumerWidget {
  /// Wired by [AppShell] so "See all"/"Details" can switch tabs instead of
  /// pushing a whole new route on top of the shell.
  final VoidCallback? onSeeAllTransactions;
  final VoidCallback? onOpenAnalytics;
  final VoidCallback? onOpenBudgets;

  /// Held by [AppShell] around the Add route; plays The Settle on release.
  final SettleSignal? settle;

  const HomeScreen({
    super.key,
    this.onSeeAllTransactions,
    this.onOpenAnalytics,
    this.onOpenBudgets,
    this.settle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(selectedMonthProvider);
    final isPast = ref.watch(selectedMonthIsPastProvider);

    // One scroll view, header included: the greeting and month row scroll
    // away instead of staying pinned over the content.
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          // The bottom inset is the nav bar: content scrolls under its glass.
          padding: EdgeInsets.fromLTRB(
            16,
            6,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const _Header(),
            const MonthSwitcher(padding: EdgeInsets.only(bottom: 4)),
            const PendingReviewCard(),
            _HeroCard(
              month: month,
              isPast: isPast,
              // A past month's budget is read-only (see BudgetsScreen).
              onSetBudget: isPast ? null : onOpenBudgets,
              settle: settle,
            ),
            const BackupNudgeCard(),
            const SubscriptionSuggestionsRow(),
            _SectionHeader(
              title: 'Where it went',
              action: 'Details',
              onTap: onOpenAnalytics,
            ),
            _BreakdownCard(month: month, settle: settle),
            _SectionHeader(
              title: 'Recent',
              action: 'See all',
              onTap: onSeeAllTransactions,
            ),
            _RecentRow(),
            const _GoalsSection(),
          ],
        ),
      ),
    );
  }
}

/// Avatar, greeting and Settings. The first thing in the Home scroll view.
class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final name = ref.watch(settingsProvider).value?.displayName?.trim();
    final hasName = name != null && name.isNotEmpty;

    return Row(
      children: [
        PressableScale(
          child: SizedBox(
            width: 48,
            height: 48,
            child: InkWell(
              key: const ValueKey('home-profile-avatar'),
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
              child: Center(
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: colors.brand,
                  child: hasName
                      ? Text(
                          avatarInitial(name)!,
                          style: TextStyle(
                            color: colors.brandOn,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        )
                      : Icon(Icons.person, size: 16, color: colors.brandOn),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            greetingFor(appNow(), name: name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.headline.copyWith(
              fontWeight: FontWeight.w800,
              color: colors.ink,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String action;
  final VoidCallback? onTap;

  const _SectionHeader({required this.title, required this.action, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: colors.ink,
              ),
            ),
          ),
          GestureDetector(
            onTap: onTap,
            child: Text(
              action,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.brand,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends ConsumerWidget {
  final MonthKey month;

  /// True for a finished month: the hero then summarises it instead of
  /// speaking about what is left to spend.
  final bool isPast;
  final VoidCallback? onSetBudget;
  final SettleSignal? settle;

  const _HeroCard({
    required this.month,
    required this.isPast,
    this.onSetBudget,
    this.settle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spentAsync = ref.watch(totalSpentForMonthProvider(month));
    final incomeAsync = ref.watch(totalIncomeForMonthProvider(month));
    final budgetsAsync = ref.watch(budgetVsSpentForMonthProvider(month));
    final currency = ref.watch(activeCurrencyProvider);
    ref.watch(todayProvider); // re-runs the pace line at midnight

    final firstLoad =
        (spentAsync.isLoading && !spentAsync.hasValue) ||
        (incomeAsync.isLoading && !incomeAsync.hasValue) ||
        (budgetsAsync.isLoading && !budgetsAsync.hasValue);

    final colors = context.colors;
    final light = Theme.of(context).brightness == Brightness.light;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.hero),
        boxShadow: light
            ? [
                BoxShadow(
                  color: colors.ink.withValues(alpha: 0.06),
                  offset: const Offset(0, 1),
                  blurRadius: 2,
                ),
                BoxShadow(
                  color: colors.ink.withValues(alpha: 0.08),
                  offset: const Offset(0, 8),
                  blurRadius: 24,
                  spreadRadius: -8,
                ),
              ]
            : null,
      ),
      child: firstLoad
          ? const SizedBox(
              height: 300,
              child: Center(child: CircularProgressIndicator()),
            )
          : _Held<(int, int, int)>(
              signal: settle,
              value: (
                spentAsync.value ?? 0,
                incomeAsync.value ?? 0,
                _budgetSpent(
                  budgetsAsync.value ?? const <BudgetVsSpent>[],
                  spentAsync.value ?? 0,
                ),
              ),
              builder: (v) => _HeroCardContent(
                month: month,
                isPast: isPast,
                spent: v.$1,
                income: v.$2,
                budgetSpent: v.$3,
                budgets: budgetsAsync.value ?? const <BudgetVsSpent>[],
                currency: currency,
                onSetBudget: onSetBudget,
                settle: settle,
              ),
            ),
    );
  }
}

/// Freezes [value] while [signal] holds, so Home keeps the old month on
/// screen behind the Add route until the settle plays.
class _Held<T> extends StatefulWidget {
  final SettleSignal? signal;
  final T value;
  final Widget Function(T value) builder;

  const _Held({
    required this.signal,
    required this.value,
    required this.builder,
  });

  @override
  State<_Held<T>> createState() => _HeldState<T>();
}

class _HeldState<T> extends State<_Held<T>> {
  late T _shown = widget.value;

  @override
  Widget build(BuildContext context) {
    final signal = widget.signal;
    if (signal == null) return widget.builder(widget.value);
    return ListenableBuilder(
      listenable: signal,
      builder: (context, _) {
        if (!signal.holding) _shown = widget.value;
        return widget.builder(_shown);
      },
    );
  }
}

/// What counts against the overall budget: the budget's own spend, which
/// leaves out entries kept outside the budget. With no overall budget there is
/// nothing to leave them out of, so it is the month's total [spent].
int _budgetSpent(List<BudgetVsSpent> budgets, int spent) =>
    budgets.where((b) => b.categoryId == null).firstOrNull?.spentPaise ?? spent;

int _overallBudget(List<BudgetVsSpent> budgets) =>
    budgets.where((b) => b.categoryId == null).firstOrNull?.budgetedPaise ?? 0;

/// The hero, driven by one controller: the ring sweeps in on first build;
/// on a settle the figure rolls old to new (roll, 450ms) while the ring
/// sweeps (sweep, 800ms). A tap ends it; reduced motion jumps.
class _HeroCardContent extends StatefulWidget {
  final MonthKey month;
  final bool isPast;

  /// Everything spent in the month: the Spent figure.
  final int spent;

  /// The part of [spent] that counts against the overall budget: the ring,
  /// the pace and what is left.
  final int budgetSpent;
  final int income;
  final List<BudgetVsSpent> budgets;
  final Currency currency;
  final VoidCallback? onSetBudget;
  final SettleSignal? settle;

  const _HeroCardContent({
    required this.month,
    required this.isPast,
    required this.spent,
    required this.budgetSpent,
    required this.income,
    required this.budgets,
    required this.currency,
    this.onSetBudget,
    this.settle,
  });

  @override
  State<_HeroCardContent> createState() => _HeroCardContentState();
}

class _HeroCardContentState extends State<_HeroCardContent>
    with SingleTickerProviderStateMixin {
  static const _rollInterval = Interval(0, 450 / 800, curve: Motion.rollCurve);

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.sweep,
  )..addStatusListener(_onStatus);
  bool _started = false;
  late int _plays = widget.settle?.plays ?? 0;

  /// Settle start values; null = entrance (ring only, figure final).
  int? _fromSpent;
  int? _fromBudgetSpent;
  int _fromIncome = 0;
  bool _crossed = false;

  double _used(int spent) {
    final budget = _overallBudget(widget.budgets);
    return budget > 0 ? (spent / budget).clamp(0.0, 1.0) : 0;
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _crossed) {
      _crossed = false;
      Haptics.warning();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduce(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(_HeroCardContent old) {
    super.didUpdateWidget(old);
    final plays = widget.settle?.plays ?? 0;
    if (plays == _plays) return;
    _plays = plays;
    _fromSpent = old.spent;
    _fromBudgetSpent = old.budgetSpent;
    _fromIncome = old.income;
    final budget = _overallBudget(widget.budgets);
    bool past(int spent, double f) => budget > 0 && spent >= budget * f;
    _crossed = [
      0.8,
      1.0,
    ].any((f) => !past(old.budgetSpent, f) && past(widget.budgetSpent, f));
    if (Motion.reduce(context)) {
      _c.value = 1;
      _onStatus(AnimationStatus.completed);
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        if (_c.isAnimating) _c.value = 1;
      },
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final from = _fromSpent;
          final fromBudget = _fromBudgetSpent;
          int roll(int a, int b) =>
              (a + (b - a) * _rollInterval.transform(t)).round();
          final ringFrom = fromBudget == null ? 0.0 : _used(fromBudget);
          return _buildHero(
            context,
            shownSpent: from == null ? widget.spent : roll(from, widget.spent),
            shownBudgetSpent: fromBudget == null
                ? widget.budgetSpent
                : roll(fromBudget, widget.budgetSpent),
            shownIncome: from == null
                ? widget.income
                : roll(_fromIncome, widget.income),
            ring:
                ringFrom +
                (_used(widget.budgetSpent) - ringFrom) *
                    Motion.sweepCurve.transform(t),
          );
        },
      ),
    );
  }

  Widget _buildHero(
    BuildContext context, {
    required int shownSpent,
    required int shownBudgetSpent,
    required int shownIncome,
    required double ring,
  }) {
    final colors = context.colors;
    final month = widget.month;
    final spent = widget.spent;
    final currency = widget.currency;
    final onSetBudget = widget.onSetBudget;
    String money(int v) => formatRupees(v, currency: currency);

    final budget = _overallBudget(widget.budgets);
    final pace = budget > 0
        ? computePace(
            spent: widget.budgetSpent,
            budget: budget,
            year: month.year,
            month: month.month,
            now: appNow(),
          )
        : null;
    final shownLeft = budget - shownBudgetSpent;

    final String label;
    final String figure;
    final Color figureColor;
    final _HeroNote? line;
    final String semantics;
    if (widget.isPast) {
      final summary = PastMonthSummary(
        spent: widget.budgetSpent,
        budget: budget,
      );
      final monthName = monthFullName(month.month);
      label = 'Spent in $monthName';
      figure = money(shownSpent);
      figureColor = colors.ink;
      switch (summary.outcome) {
        case MonthOutcome.noBudget:
          line = _HeroNote(
            icon: Icons.info_outline_rounded,
            color: colors.ink3,
            text: 'No budget set for $monthName',
          );
          semantics = '${money(spent)} spent in $monthName, no budget set';
        case MonthOutcome.over:
          line = _HeroNote(
            icon: Icons.error_outline_rounded,
            color: colors.crit,
            chip: 'Over by ${money(summary.margin)}',
            text: 'of ${money(budget)} budget',
            textFirst: true,
          );
          semantics =
              '${money(spent)} spent in $monthName, ${money(summary.margin)} '
              'over the ${money(budget)} budget';
        case MonthOutcome.under:
          line = _HeroNote(
            icon: Icons.check_circle_outline_rounded,
            color: colors.goodInk,
            chip: 'Under by ${money(summary.margin)}',
            text: 'of ${money(budget)} budget',
            textFirst: true,
          );
          semantics =
              '${money(spent)} spent in $monthName, ${money(summary.margin)} '
              'under the ${money(budget)} budget';
        case MonthOutcome.onBudget:
          line = _HeroNote(
            icon: Icons.check_circle_outline_rounded,
            color: colors.goodInk,
            chip: 'On budget',
            text: 'of ${money(budget)} budget',
            textFirst: true,
          );
          semantics =
              '${money(spent)} spent in $monthName, exactly the '
              '${money(budget)} budget';
      }
    } else if (pace == null) {
      label = 'Spent this month';
      figure = money(shownSpent);
      figureColor = colors.ink;
      line = _HeroNote(
        icon: Icons.info_outline_rounded,
        color: colors.ink3,
        text: 'No budget set',
      );
      semantics = '${money(spent)} spent, no budget set';
    } else if (pace.state == PaceState.over) {
      label = 'Budget used up';
      figure = shownLeft < 0 ? '${money(-shownLeft)} over' : money(shownLeft);
      figureColor = colors.crit;
      line = _HeroNote(
        icon: Icons.error_outline_rounded,
        color: colors.crit,
        text: pace.daysLeft == null
            ? 'Month closed past budget.'
            : '${_days(pace.daysLeft!)} left in the month.',
      );
      semantics = '${money(-pace.left)} past the ${money(budget)} budget';
    } else {
      label = 'Left to spend';
      figure = money(shownLeft < 0 ? 0 : shownLeft);
      figureColor = colors.ink;
      final ahead = pace.state == PaceState.ahead;
      final status = ahead ? 'Over pace' : 'On track';
      line = pace.points == null
          ? null
          : _HeroNote(
              icon: ahead
                  ? Icons.trending_up_rounded
                  : Icons.check_circle_outline_rounded,
              color: ahead ? colors.warn : colors.goodInk,
              chip: status,
              text: pace.left > 0
                  ? '${money(pace.perDay!)}/day for ${_days(pace.daysLeft!)} left'
                  : '',
            );
      semantics =
          '${money(pace.left)} left of ${money(budget)}'
          '${line == null ? '' : ', ${status.toLowerCase()}'}';
    }

    final used = pace?.used ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.secondary.copyWith(color: colors.ink2)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            figure,
            maxLines: 1,
            style: AppType.hero.copyWith(color: figureColor),
          ),
        ),
        AnimatedSwitcher(
          duration: Motion.fast,
          child: line == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: ValueKey(line.signature),
                  padding: const EdgeInsets.only(top: 8),
                  child: line,
                ),
        ),
        if (pace == null && onSetBudget != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            // Tonal pill; no empty ring, which read as a spinner.
            child: TextButton.icon(
              key: const ValueKey('home-hero-set-budget-btn'),
              onPressed: onSetBudget,
              style: TextButton.styleFrom(
                foregroundColor: colors.brand,
                backgroundColor: colors.brandSoft,
                shape: const StadiumBorder(),
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text('Set budget', style: AppType.headline),
            ),
          ),
        const SizedBox(height: 20),
        if (pace != null) ...[
          Center(
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(
                end: used >= 1
                    ? colors.crit
                    : used >= 0.8
                    ? colors.warn
                    : colors.data,
              ),
              duration: Motion.of(context, Motion.short),
              curve: Motion.shortCurve,
              builder: (context, ringColor, center) => RepaintBoundary(
                child: BudgetRing(
                  size: 168,
                  strokeWidth: 12,
                  progress: ring,
                  pace: pace.elapsed,
                  paceColor: colors.ink,
                  semanticLabel: semantics,
                  trackColor: colors.dataTrack,
                  progressColor: ringColor ?? colors.data,
                  dotColor: colors.brand,
                  haloColor: colors.card,
                  center: center!,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${(used * 100).round()}%',
                          style: AppType.title.copyWith(
                            color: pace.state == PaceState.over
                                ? colors.crit
                                : colors.ink,
                          ),
                        ),
                        TextSpan(
                          text:
                              ' of ${formatRupeesCompact(budget, currency: currency)}',
                          style: AppType.caption.copyWith(color: colors.ink2),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
        Container(
          padding: const EdgeInsets.only(top: 16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: Row(
            // Top-aligned: the Spent note must not push Income down.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _MiniFigure(
                  label: 'Spent',
                  value: money(shownSpent),
                  icon: Icons.arrow_outward_rounded,
                  color: colors.ink,
                  // The part kept out of the budget, so Spent still adds up
                  // against what the ring and "left" show.
                  note: budget > 0 && spent > widget.budgetSpent
                      ? '${money(spent - widget.budgetSpent)} outside budget'
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MiniFigure(
                  label: 'Income',
                  value: money(shownIncome),
                  icon: Icons.south_west_rounded,
                  color: colors.goodInk,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// What sits under the hero figure: a state icon plus words, never color
/// alone. With a [chip] it reads as a status pill next to [text]; without
/// one, as the icon leading a plain sentence.
class _HeroNote extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String? chip;
  final String text;

  /// Puts [text] before the chip instead of after it.
  final bool textFirst;

  const _HeroNote({
    required this.icon,
    required this.color,
    this.chip,
    required this.text,
    this.textFirst = false,
  });

  String get signature => '$chip|$text';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = tabularFigures(
      AppType.secondary.copyWith(color: colors.ink2),
    );
    final chipText = chip;
    if (chipText == null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: style)),
        ],
      );
    }

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              chipText,
              style: tabularFigures(
                AppType.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final sentence = text.isEmpty ? null : Text(text, style: style);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (textFirst && sentence != null) sentence,
        pill,
        if (!textFirst && sentence != null) sentence,
      ],
    );
  }
}

class _MiniFigure extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  /// A small line under the value, if there is something to add.
  final String? note;

  const _MiniFigure({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: AppType.caption.copyWith(color: colors.ink3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: tabularFigures(AppType.headline.copyWith(color: color)),
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              note!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.caption.copyWith(color: colors.ink3),
            ),
          ),
      ],
    );
  }
}

/// "Where it went": a donut and its legend.
class _BreakdownCard extends ConsumerWidget {
  final MonthKey month;
  final SettleSignal? settle;

  const _BreakdownCard({required this.month, this.settle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final spendAsync = ref.watch(spendByCategoryForMonthProvider(month));
    final currency = ref.watch(activeCurrencyProvider);
    final emptyText = ref.watch(selectedMonthIsPastProvider)
        ? 'No spending in ${monthFullName(month.month)}'
        : 'No spending yet this month';

    if (spendAsync.isLoading && !spendAsync.hasValue) {
      return const _Card(
        child: SizedBox(
          height: 130,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final spend = spendAsync.value ?? const <CategorySpend>[];
    if (spend.isEmpty) {
      return _Card(
        child: SizedBox(
          height: 90,
          child: Center(
            child: Text(
              emptyText,
              style: AppType.secondary.copyWith(color: colors.ink3),
            ),
          ),
        ),
      );
    }
    return _Card(
      child: _Held<List<BreakdownSlice>>(
        signal: settle,
        value: breakdownSlices(spend, colors),
        builder: (slices) =>
            CategoryBreakdown(slices: slices, currency: currency),
      ),
    );
  }
}

class _RecentRow extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final recentAsync = ref.watch(recentTransactionsProvider(10));
    final categoriesAsync = ref.watch(categoriesProvider);
    final currency = ref.watch(activeCurrencyProvider);

    return recentAsync.when(
      loading: () => const SizedBox(
        height: 118,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (err, st) => SizedBox(
        height: 60,
        child: Center(
          child: Text(
            'Could not load recent activity',
            style: TextStyle(color: colors.crit),
          ),
        ),
      ),
      data: (transactions) {
        if (transactions.isEmpty) {
          return SizedBox(
            height: 100,
            child: Center(
              child: EmptyState(
                icon: Icons.bolt_outlined,
                title: 'No spends yet',
                subtitle: 'Tap + to add your first',
                iconSize: 40,
              ),
            ),
          );
        }
        final categoriesById = {
          for (final c in categoriesAsync.value ?? const <Category>[]) c.id: c,
        };
        // Intrinsic height (min 120 per card) so a larger font scale grows
        // the row instead of clipping the time line; ten cards are cheap to
        // lay out eagerly.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, tx) in transactions.indexed) ...[
                  if (index > 0) const SizedBox(width: 10),
                  Builder(
                    builder: (context) {
                      final category = categoriesById[tx.categoryId];
                      final visual = category != null
                          ? categoryVisual(category, colors)
                          : CategoryVisual(
                              color: colors.categories.other,
                              icon: Icons.category,
                            );
                      final isIncome = tx.type == TransactionType.income;
                      return _RecentCard(
                        title: tx.payee?.trim().isNotEmpty == true
                            ? tx.payee!
                            : (category?.name ?? 'Transaction'),
                        amount: formatSignedAmount(
                          tx.amountPaise,
                          tx.type,
                          currency: currency,
                        ),
                        isIncome: isIncome,
                        time: formatRelativeTime(tx.occurredAt),
                        icon: isIncome
                            ? Icons.arrow_downward_rounded
                            : visual.icon,
                        iconColor: isIncome ? colors.good : visual.color,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RecentCard extends StatelessWidget {
  final String title;

  /// Signed, as on the Activity rows ("−₹1,560", "+₹95,000").
  final String amount;
  final bool isIncome;
  final String time;
  final IconData icon;
  final Color iconColor;

  const _RecentCard({
    required this.title,
    required this.amount,
    required this.isIncome,
    required this.time,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 116,
      constraints: const BoxConstraints(minHeight: 120),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.line2),
      ),
      // Height comes from content (the row is intrinsic); a large total
      // scales down horizontally instead of widening the card.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          CategoryIconBubble(icon: icon, color: iconColor, size: 34),
          const SizedBox(height: 9),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount,
              maxLines: 1,
              softWrap: false,
              style: tabularFigures(
                TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: isIncome ? colors.goodInk : colors.ink,
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            time,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
        ],
      ),
    );
  }
}

/// Home's "Savings goals" block. With no goal yet it is one slim row that
/// opens the goals screen; once one exists, the section header plus the
/// summary [_GoalsPeekCard].
class _GoalsSection extends ConsumerWidget {
  const _GoalsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goalsAsync = ref.watch(savingsGoalsProvider);
    if (goalsAsync.isLoading && !goalsAsync.hasValue) {
      return const SizedBox.shrink();
    }
    final goals = goalsAsync.value ?? const <SavingsGoal>[];
    if (goals.isEmpty) return const _GoalsStartRow();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'Savings goals',
          action: 'See all',
          onTap: () => _openGoals(context),
        ),
        _GoalsPeekCard(goals: goals),
      ],
    );
  }
}

void _openGoals(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const GoalsScreen()));

/// "Savings goals · Start one": all Home shows until a goal exists.
class _GoalsStartRow extends StatelessWidget {
  const _GoalsStartRow();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.control);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Semantics(
        button: true,
        label: 'Savings goals, start one',
        excludeSemantics: true,
        onTap: () => _openGoals(context),
        child: PressableScale(
          child: Material(
            color: colors.card,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: colors.line2),
            ),
            child: InkWell(
              key: const ValueKey('home-goals-start-row'),
              borderRadius: radius,
              onTap: () => _openGoals(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.only(left: 14, right: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.savings_outlined,
                        size: 20,
                        color: colors.ink3,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'Savings goals',
                                style: TextStyle(color: colors.ink),
                              ),
                              TextSpan(
                                text: ' · ',
                                style: TextStyle(color: colors.ink3),
                              ),
                              TextSpan(
                                text: 'Start one',
                                style: TextStyle(color: colors.brand),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.secondary.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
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
      ),
    );
  }
}

/// Compact "Savings goals" peek: a count + total saved across every goal,
/// tapping through to the full [GoalsScreen] - Home only ever shows a
/// summary, never per-goal detail.
class _GoalsPeekCard extends ConsumerWidget {
  final List<SavingsGoal> goals;

  const _GoalsPeekCard({required this.goals});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);

    Widget tappableCard(Widget child) {
      return PressableScale(
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            key: const ValueKey('home-goals-card'),
            borderRadius: BorderRadius.circular(20),
            onTap: () => _openGoals(context),
            child: _Card(child: child),
          ),
        ),
      );
    }

    var totalSaved = 0;
    var totalTarget = 0;
    for (final goal in goals) {
      totalSaved += goal.savedPaise;
      totalTarget += goal.targetPaise;
    }
    final fraction = totalTarget > 0 ? totalSaved / totalTarget : 0.0;

    return tappableCard(
      Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.brandSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.savings_rounded, color: colors.brand, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${goals.length} savings goal${goals.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${formatRupeesCompact(totalSaved, currency: currency)} saved of '
                  '${formatRupeesCompact(totalTarget, currency: currency)} · '
                  '${(fraction * 100).round()}%',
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
