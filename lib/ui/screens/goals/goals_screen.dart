import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';

import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/goal_visuals.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/budget_ring.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/pressable_scale.dart';
import 'add_to_savings_sheet.dart';
import 'goal_form_sheet.dart';

/// Savings goals: browse, create, edit and delete [SavingsGoal]s, and put
/// money toward one. Reached from Home's "Savings goals" section.
class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final currency = ref.watch(activeCurrencyProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Goals')),
      body: SafeArea(
        child: goalsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Center(
            child: Text(
              'Could not load goals',
              style: TextStyle(color: colors.crit),
            ),
          ),
          data: (goals) => _GoalsBody(goals: goals, currency: currency),
        ),
      ),
    );
  }
}

class _GoalsBody extends StatelessWidget {
  final List<SavingsGoal> goals;
  final Currency currency;

  const _GoalsBody({required this.goals, required this.currency});

  @override
  Widget build(BuildContext context) {
    // Computed once for the whole list rather than per card - a goal's
    // overdue-ness only needs to be accurate to "this render," not to the
    // exact millisecond each card happens to build.
    final now = DateTime.now();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (goals.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: EmptyState(
                icon: Icons.savings_outlined,
                title: 'No savings goals yet',
                subtitle: 'Add a goal to start putting money toward something.',
              ),
            ),
          )
        else
          for (final goal in goals)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _GoalCard(goal: goal, currency: currency, now: now),
            ),
        const SizedBox(height: 2),
        _AddGoalButton(onTap: () => _openSheet(context, const GoalFormSheet())),
      ],
    );
  }
}

void _openSheet(BuildContext context, Widget sheet) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => sheet,
  );
}

class _GoalCard extends StatelessWidget {
  final SavingsGoal goal;
  final Currency currency;
  final DateTime now;

  const _GoalCard({
    required this.goal,
    required this.currency,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = goalVisual(goal, colors);
    final fraction = goal.targetPaise > 0
        ? goal.savedPaise / goal.targetPaise
        : 0.0;
    final isComplete = goal.savedPaise >= goal.targetPaise;
    final deadline = goal.deadline;
    final isOverdue = deadline != null && !isComplete && deadline.isBefore(now);

    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          key: ValueKey('goal-row-${goal.id}'),
          onTap: () => _openSheet(context, AddToSavingsSheet(goal: goal)),
          borderRadius: BorderRadius.circular(20),
          child: _Card(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BudgetRing(
                  size: 72,
                  strokeWidth: 10,
                  progress: fraction,
                  trackColor: colors.card2,
                  progressColor: visual.color,
                  dotColor: colors.brand,
                  haloColor: colors.card,
                  center: CategoryIconBubble(
                    icon: visual.icon,
                    color: visual.color,
                    size: 38,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              goal.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: colors.ink,
                              ),
                            ),
                          ),
                          // Its own gesture detector claims the tap before
                          // it can bubble to the card's outer InkWell.
                          GestureDetector(
                            key: ValueKey('goal-edit-btn-${goal.id}'),
                            onTap: () => _openSheet(
                              context,
                              GoalFormSheet(editing: goal),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.edit_outlined,
                                size: 15,
                                color: colors.ink3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${formatRupees(goal.savedPaise, currency: currency)} / '
                        '${formatRupees(goal.targetPaise, currency: currency)}',
                        style: tabularFigures(
                          TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.ink2,
                          ),
                        ),
                      ),
                      if (isComplete) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Goal reached',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: colors.goodInk,
                          ),
                        ),
                      ] else if (deadline != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Due ${formatDayLabel(deadline)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isOverdue ? colors.crit : colors.ink3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddGoalButton extends StatelessWidget {
  final VoidCallback onTap;

  const _AddGoalButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const ValueKey('goal-add-btn'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.brand, width: 1.5),
            ),
            child: Center(
              child: Text(
                '+ Add goal',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: colors.brand,
                ),
              ),
            ),
          ),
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
