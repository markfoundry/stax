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
import '../../utils/pace.dart';
import '../../widgets/budget_ring.dart';
import '../../widgets/category_donut.dart';
import '../../widgets/category_stack.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/pressable_scale.dart';
import 'subscription_suggestions_row.dart';
import '../goals/goals_screen.dart';
import '../pending/pending_screen.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';
import 'backup_nudge_card.dart';

/// Stack on Home (M4). False falls back to the donut card.
const kHomeStack = true;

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

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(month: month),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  const PendingReviewCard(),
                  const BackupNudgeCard(),
                  _HeroCard(
                    month: month,
                    onSetBudget: onOpenBudgets,
                    settle: settle,
                  ),
                  const SubscriptionSuggestionsRow(),
                  _SectionHeader(
                    title: 'Where it went',
                    action: 'Details',
                    onTap: onOpenAnalytics,
                  ),
                  _StackCard(month: month, settle: settle),
                  _SectionHeader(
                    title: 'Recent',
                    action: 'See all',
                    onTap: onSeeAllTransactions,
                  ),
                  _RecentRow(),
                  _SectionHeader(
                    title: 'Savings goals',
                    action: 'See all',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const GoalsScreen()),
                    ),
                  ),
                  const _GoalsPeekCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  final MonthKey month;

  const _Header({required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final name = ref.watch(settingsProvider).value?.displayName?.trim();
    final hasName = name != null && name.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Money Manager',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.ink3,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 14, color: colors.ink3),
                    Flexible(
                      child: Text(
                        monthFullName(month.month),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.brand,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    PressableScale(
                      child: InkWell(
                        key: const ValueKey('home-profile-avatar'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ProfileScreen(),
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: colors.brand,
                          child: hasName
                              ? Text(
                                  name[0].toUpperCase(),
                                  style: TextStyle(
                                    color: colors.brandOn,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                )
                              : Icon(
                                  Icons.person,
                                  size: 15,
                                  color: colors.brandOn,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        hasName ? 'Hi, $name' : 'Hi there',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: colors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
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
      ),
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
  final VoidCallback? onSetBudget;
  final SettleSignal? settle;

  const _HeroCard({required this.month, this.onSetBudget, this.settle});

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
          : _Held<(int, int)>(
              signal: settle,
              value: (spentAsync.value ?? 0, incomeAsync.value ?? 0),
              builder: (v) => _HeroCardContent(
                month: month,
                spent: v.$1,
                income: v.$2,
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

int _overallBudget(List<BudgetVsSpent> budgets) =>
    budgets.where((b) => b.categoryId == null).firstOrNull?.budgetedPaise ?? 0;

/// The hero, driven by one controller: the ring sweeps in on first build;
/// on a settle the figure rolls old to new (roll, 450ms) while the ring
/// sweeps (sweep, 800ms). A tap ends it; reduced motion jumps.
class _HeroCardContent extends StatefulWidget {
  final MonthKey month;
  final int spent;
  final int income;
  final List<BudgetVsSpent> budgets;
  final Currency currency;
  final VoidCallback? onSetBudget;
  final SettleSignal? settle;

  const _HeroCardContent({
    required this.month,
    required this.spent,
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
    _fromIncome = old.income;
    final budget = _overallBudget(widget.budgets);
    bool past(int spent, double f) => budget > 0 && spent >= budget * f;
    _crossed = [
      0.8,
      1.0,
    ].any((f) => !past(old.spent, f) && past(widget.spent, f));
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
          int roll(int a, int b) =>
              (a + (b - a) * _rollInterval.transform(t)).round();
          final ringFrom = from == null ? 0.0 : _used(from);
          return _buildHero(
            context,
            shownSpent: from == null ? widget.spent : roll(from, widget.spent),
            shownIncome: from == null
                ? widget.income
                : roll(_fromIncome, widget.income),
            ring:
                ringFrom +
                (_used(widget.spent) - ringFrom) *
                    Motion.sweepCurve.transform(t),
          );
        },
      ),
    );
  }

  Widget _buildHero(
    BuildContext context, {
    required int shownSpent,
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
            spent: spent,
            budget: budget,
            year: month.year,
            month: month.month,
            now: appNow(),
          )
        : null;
    final shownLeft = budget - shownSpent;

    final String label;
    final String figure;
    final Color figureColor;
    final _PaceLine? line;
    final String semantics;
    if (pace == null) {
      label = 'Spent this month';
      figure = money(shownSpent);
      figureColor = colors.ink;
      line = _PaceLine(
        icon: Icons.info_outline_rounded,
        color: colors.ink3,
        lead: '',
        state: 'No budget set',
        stateColor: colors.ink2,
      );
      semantics = '${money(spent)} spent, no budget set';
    } else if (pace.state == PaceState.over) {
      label = 'Budget used up';
      figure = shownLeft < 0 ? '${money(-shownLeft)} over' : money(shownLeft);
      figureColor = colors.crit;
      line = _PaceLine(
        icon: Icons.error_outline_rounded,
        color: colors.crit,
        lead: '',
        state: pace.daysLeft == null
            ? 'Month closed past budget.'
            : '${_days(pace.daysLeft!)} left in the month.',
        stateColor: colors.ink2,
      );
      semantics = '${money(-pace.left)} past the ${money(budget)} budget';
    } else {
      label = 'Left to spend';
      figure = money(shownLeft < 0 ? 0 : shownLeft);
      figureColor = colors.ink;
      final points = pace.points;
      final ahead = pace.state == PaceState.ahead;
      final paceWords = points == null
          ? null
          : points == 0
          ? 'On pace.'
          : '${points.abs()}% ${ahead ? 'ahead of' : 'under'} pace.';
      line = paceWords == null
          ? null
          : _PaceLine(
              icon: ahead
                  ? Icons.trending_up_rounded
                  : Icons.check_circle_outline_rounded,
              color: ahead ? colors.warn : colors.good,
              lead: pace.left > 0
                  ? '${money(pace.perDay!)} a day for ${_days(pace.daysLeft!)}. '
                  : '',
              state: paceWords,
              stateColor: ahead ? colors.warn : colors.goodInk,
            );
      semantics =
          '${money(pace.left)} left of ${money(budget)}'
          '${paceWords == null ? '' : ', ${paceWords.replaceAll('.', '').toLowerCase()}'}';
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
                  key: ValueKey('${line.lead}${line.state}'),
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
            children: [
              Expanded(
                child: _MiniFigure(
                  label: 'Spent',
                  value: money(shownSpent),
                  icon: Icons.arrow_outward_rounded,
                  color: colors.ink,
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

/// One pace sentence: a state icon plus words, never color alone.
class _PaceLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String lead;
  final String state;
  final Color stateColor;

  const _PaceLine({
    required this.icon,
    required this.color,
    required this.lead,
    required this.state,
    required this.stateColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: lead),
                TextSpan(
                  text: state,
                  style: TextStyle(
                    color: stateColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            style: tabularFigures(
              AppType.secondary.copyWith(color: colors.ink2),
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniFigure extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _MiniFigure({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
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
      ],
    );
  }
}

/// "Where it went": the Stack (or the donut when [kHomeStack] is off).
class _StackCard extends ConsumerWidget {
  final MonthKey month;
  final SettleSignal? settle;

  const _StackCard({required this.month, this.settle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final spendAsync = ref.watch(spendByCategoryForMonthProvider(month));
    final budgets = ref.watch(budgetVsSpentForMonthProvider(month)).value;
    final currency = ref.watch(activeCurrencyProvider);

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
              'No spending yet this month',
              style: AppType.secondary.copyWith(color: colors.ink3),
            ),
          ),
        ),
      );
    }
    if (!kHomeStack) {
      return CategoryDonutCard(spend: spend, currency: currency);
    }
    final budget = _overallBudget(budgets ?? const <BudgetVsSpent>[]);
    return _Card(
      child: _Held<List<StackSlab>>(
        signal: settle,
        value: stackSlabs(spend, colors),
        builder: (slabs) => CategoryStack(
          slabs: slabs,
          budget: budget > 0 ? budget : null,
          currency: currency,
        ),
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
                        paise: tx.amountPaise,
                        isIncome: isIncome,
                        time: formatRelativeTime(tx.occurredAt),
                        icon: isIncome
                            ? Icons.arrow_downward_rounded
                            : visual.icon,
                        iconColor: isIncome ? colors.good : visual.color,
                        currency: currency,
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
  final int paise;
  final bool isIncome;
  final String time;
  final IconData icon;
  final Color iconColor;
  final Currency currency;

  const _RecentCard({
    required this.title,
    required this.paise,
    required this.isIncome,
    required this.time,
    required this.icon,
    required this.iconColor,
    required this.currency,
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
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isIncome
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 11,
                color: isIncome ? colors.goodInk : colors.ink3,
              ),
              const SizedBox(width: 2),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatRupees(paise, currency: currency),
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
              ),
            ],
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

/// Compact "Savings goals" peek: a count + total saved across every goal,
/// tapping through to the full [GoalsScreen] - Home only ever shows a
/// summary, never per-goal detail.
class _GoalsPeekCard extends ConsumerWidget {
  const _GoalsPeekCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final currency = ref.watch(activeCurrencyProvider);

    Widget tappableCard(Widget child) {
      return PressableScale(
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            key: const ValueKey('home-goals-card'),
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const GoalsScreen())),
            child: _Card(child: child),
          ),
        ),
      );
    }

    final firstLoad = goalsAsync.isLoading && !goalsAsync.hasValue;
    if (firstLoad) {
      return tappableCard(
        const SizedBox(
          height: 56,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final goals = goalsAsync.value ?? const <SavingsGoal>[];
    if (goals.isEmpty) {
      return tappableCard(
        const EmptyState(
          icon: Icons.savings_outlined,
          title: 'No savings goals yet',
          subtitle: 'Tap to start one',
          iconSize: 36,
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
