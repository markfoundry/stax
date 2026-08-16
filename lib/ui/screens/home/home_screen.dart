import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/budget_ring.dart';
import '../../widgets/category_donut.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/pressable_scale.dart';
import '../goals/goals_screen.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';

class HomeScreen extends ConsumerWidget {
  /// Wired by [AppShell] so "See all"/"Details" can switch tabs instead of
  /// pushing a whole new route on top of the shell.
  final VoidCallback? onSeeAllTransactions;
  final VoidCallback? onOpenAnalytics;

  const HomeScreen({
    super.key,
    this.onSeeAllTransactions,
    this.onOpenAnalytics,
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
                  _HeroCard(month: month),
                  _SectionHeader(
                    title: 'Where it went',
                    action: 'Details',
                    onTap: onOpenAnalytics,
                  ),
                  _DonutCard(month: month),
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
                    Text(
                      'Money Manager',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.ink3,
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 14, color: colors.ink3),
                    Text(
                      monthFullName(month.month),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.brand,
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
                    Text(
                      hasName ? 'Hi, $name' : 'Hi there',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.ink,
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: colors.ink,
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

  const _HeroCard({required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spentAsync = ref.watch(totalSpentForMonthProvider(month));
    final incomeAsync = ref.watch(totalIncomeForMonthProvider(month));
    final budgetsAsync = ref.watch(budgetVsSpentForMonthProvider(month));
    final currency = ref.watch(activeCurrencyProvider);

    final firstLoad =
        (spentAsync.isLoading && !spentAsync.hasValue) ||
        (incomeAsync.isLoading && !incomeAsync.hasValue) ||
        (budgetsAsync.isLoading && !budgetsAsync.hasValue);

    final card = _Card(
      child: firstLoad
          ? const SizedBox(
              height: 260,
              child: Center(child: CircularProgressIndicator()),
            )
          : _HeroCardContent(
              month: month,
              spent: spentAsync.value ?? 0,
              income: incomeAsync.value ?? 0,
              budgets: budgetsAsync.value ?? const <BudgetVsSpent>[],
              currency: currency,
            ),
    );
    return card;
  }
}

class _HeroCardContent extends StatelessWidget {
  final MonthKey month;
  final int spent;
  final int income;
  final List<BudgetVsSpent> budgets;
  final Currency currency;

  const _HeroCardContent({
    required this.month,
    required this.spent,
    required this.income,
    required this.budgets,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    BudgetVsSpent? overall;
    for (final b in budgets) {
      if (b.categoryId == null) {
        overall = b;
        break;
      }
    }
    final budgetAmount = overall?.budgetedPaise ?? 0;
    final hasBudget = budgetAmount > 0;
    // Two separate values on purpose. The ring can only draw 0..1, but the
    // caption must report the true figure: clamping both meant 250% of
    // budget read "100% of ₹60,000", pixel-identical to landing exactly on
    // budget, on the screen the user opens most.
    final usedFraction = hasBudget ? spent / budgetAmount : 0.0;
    final progress = usedFraction.clamp(0.0, 1.0);
    final isOverBudget = hasBudget && spent > budgetAmount;

    final now = DateTime.now();
    final isCurrentMonth = month.year == now.year && month.month == now.month;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final daysLeft = isCurrentMonth ? (daysInMonth - now.day + 1) : daysInMonth;
    final remaining = hasBudget ? (budgetAmount - spent) : 0;
    final safePerDay = (hasBudget && daysLeft > 0)
        ? (remaining > 0 ? remaining ~/ daysLeft : 0)
        : 0;

    return Column(
      children: [
        Text(
          'Spent in ${monthFullName(month.month)}',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: colors.ink3,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _DuoFigure(
                label: 'Spends',
                paise: spent,
                icon: Icons.arrow_upward_rounded,
                color: colors.ink,
                alignEnd: false,
                currency: currency,
              ),
            ),
            Expanded(
              child: _DuoFigure(
                label: 'Income',
                paise: income,
                icon: Icons.arrow_downward_rounded,
                color: colors.goodInk,
                alignEnd: true,
                currency: currency,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        BudgetRing(
          progress: progress,
          trackColor: colors.dataTrack,
          progressColor: colors.data,
          dotColor: colors.brand,
          haloColor: colors.card,
          center: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_upward_rounded, size: 14, color: colors.ink3),
              const SizedBox(height: 2),
              Text(
                formatRupeesCompact(spent, currency: currency),
                style: tabularFigures(
                  TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: colors.ink,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasBudget
                    ? '${(usedFraction * 100).round()}% of ${formatRupeesCompact(budgetAmount, currency: currency)}'
                    : 'No budget set',
                style: tabularFigures(
                  TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: !hasBudget
                        ? colors.ink3
                        : isOverBudget
                        ? colors.crit
                        : colors.brand,
                  ),
                ),
              ),
              if (isOverBudget) ...[
                const SizedBox(height: 3),
                Text(
                  '${formatRupeesCompact(spent - budgetAmount, currency: currency)} over',
                  style: tabularFigures(
                    TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: colors.crit,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.only(top: 14),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: Row(
            children: [
              _TripStat(
                label: 'Income',
                value: formatRupeesCompact(income, currency: currency),
                valueColor: colors.goodInk,
              ),
              _TripStat(
                label: 'Safe/day',
                value: hasBudget
                    ? formatRupeesCompact(safePerDay, currency: currency)
                    : '—',
              ),
              _TripStat(
                label: 'Days left',
                value: isCurrentMonth ? '$daysLeft' : '—',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DuoFigure extends StatelessWidget {
  final String label;
  final int paise;
  final IconData icon;
  final Color color;
  final bool alignEnd;
  final Currency currency;

  const _DuoFigure({
    required this.label,
    required this.paise,
    required this.icon,
    required this.color,
    required this.alignEnd,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final crossAxis = alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    // Flexible + FittedBox, because this Row only ever gets half the card's
    // width (~147px on a 360dp phone) while formatRupees renders the full
    // ungrouped amount at 21pt bold. A large monthly total like ₹9,99,99,999
    // overflowed at ordinary text scale, no accessibility settings needed -
    // the neighbouring _TripStat avoided it only by using the compact
    // format. Scaling down beats truncating here: the figure stays readable
    // and complete instead of losing its most significant digits.
    final row = [
      Icon(icon, size: 15, color: color),
      const SizedBox(width: 4),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            formatRupees(paise, currency: currency),
            maxLines: 1,
            softWrap: false,
            style: tabularFigures(
              TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: crossAxis,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: colors.ink3,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: alignEnd ? row.reversed.toList() : row,
        ),
      ],
    );
  }
}

class _TripStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _TripStat({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: tabularFigures(
              TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: valueColor ?? colors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Caps [spend] (already sorted largest-first by the repo) to at most
/// [cap] rows for the donut + legend: keeps the top `cap - 1` categories
/// and folds everything past that into a single "Other" bucket - merged
/// into an existing "Other" category if the top set already has one,
/// rather than showing two "Other" rows.
List<CategorySpend> _capCategoriesWithOther(
  List<CategorySpend> spend, {
  int cap = 6,
}) {
  if (spend.length <= cap) return spend;

  final kept = spend.sublist(0, cap - 1);
  final folded = spend.sublist(cap - 1);
  final foldedTotal = folded.fold<int>(0, (sum, s) => sum + s.totalPaise);

  final otherIndex = kept.indexWhere(
    (s) => s.categoryName.toLowerCase() == 'other',
  );
  final List<CategorySpend> result;
  if (otherIndex != -1) {
    final existing = kept[otherIndex];
    kept[otherIndex] = CategorySpend(
      categoryId: existing.categoryId,
      categoryName: existing.categoryName,
      categoryColor: existing.categoryColor,
      totalPaise: existing.totalPaise + foldedTotal,
    );
    result = kept;
  } else {
    result = [
      ...kept,
      CategorySpend(
        categoryId: -1,
        categoryName: 'Other',
        categoryColor: '#78909C',
        totalPaise: foldedTotal,
      ),
    ];
  }
  // Re-sort: folding into an existing "Other" (or a large enough tail) can
  // push it above categories still ranked ahead of it in `kept`.
  return result..sort((a, b) => b.totalPaise.compareTo(a.totalPaise));
}

class _DonutCard extends ConsumerWidget {
  final MonthKey month;

  const _DonutCard({required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final spendAsync = ref.watch(spendByCategoryForMonthProvider(month));
    final currency = ref.watch(activeCurrencyProvider);

    final firstLoad = spendAsync.isLoading && !spendAsync.hasValue;
    if (firstLoad) {
      return const _Card(
        child: SizedBox(
          height: 130,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final spend = _capCategoriesWithOther(
      spendAsync.value ?? const <CategorySpend>[],
    );
    if (spend.isEmpty) {
      return _Card(
        child: SizedBox(
          height: 90,
          child: Center(
            child: Text(
              'No spending yet this month',
              style: TextStyle(color: colors.ink3, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      );
    }

    final total = spend.fold<int>(0, (sum, s) => sum + s.totalPaise);
    final visuals = [
      for (final s in spend)
        categoryVisualForNameAndColor(s.categoryName, s.categoryColor, colors),
    ];

    return _Card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          CategoryDonut(
            trackColor: colors.card2,
            slices: [
              for (var i = 0; i < spend.length; i++)
                DonutSlice(
                  value: spend[i].totalPaise.toDouble(),
                  color: visuals[i].color,
                ),
            ],
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'TOTAL',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: colors.ink3,
                  ),
                ),
                Text(
                  formatRupeesCompact(total, currency: currency),
                  style: tabularFigures(
                    TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < spend.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3.5),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: visuals[i].color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            spend[i].categoryName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.ink2,
                            ),
                          ),
                        ),
                        Text(
                          total > 0
                              ? '${(spend[i].totalPaise * 100 / total).round()}%'
                              : '0%',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: colors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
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
        return SizedBox(
          height: 118,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: transactions.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final tx = transactions[index];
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
                icon: isIncome ? Icons.arrow_downward_rounded : visual.icon,
                iconColor: isIncome ? colors.good : visual.color,
                currency: currency,
              );
            },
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.line2),
      ),
      // The parent locks these cards to a fixed height in a horizontal
      // ListView, which imposes a tight cross-axis constraint - so this
      // Column has no room to grow. mainAxisSize.min plus a Flexible amount
      // row keeps a large total (or a bigger system font scale) from
      // overflowing that fixed box; the amount scales down rather than
      // spilling out of the card.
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
          Flexible(
            child: Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: colors.ink3,
              ),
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
