import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';

import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/formatters.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/pressable_scale.dart';
import 'recurring_form_sheet.dart';
import 'suggested_subscriptions_section.dart';
import '../../theme/motion.dart';

/// Recurring entries: browse, add, edit and delete [RecurringRule]
/// templates, reached from Settings. Add/edit both go through
/// [RecurringFormSheet]; delete is swipe-to-delete with a confirm dialog.
/// [_RecurringEntriesScreenState.initState] also fires a one-off
/// [RecurringRuleRepository.generateDueTransactions] call - a lazy catch-up
/// for a rule that comes due while the app is already open; the main one
/// (a fresh launch) is wired in main.dart instead.
class RecurringEntriesScreen extends ConsumerStatefulWidget {
  const RecurringEntriesScreen({super.key});

  @override
  ConsumerState<RecurringEntriesScreen> createState() =>
      _RecurringEntriesScreenState();
}

class _RecurringEntriesScreenState
    extends ConsumerState<RecurringEntriesScreen> {
  /// Ids swiped-to-delete but not yet reflected by [recurringRulesProvider]
  /// (the delete is async) - see transactions_screen.dart's identical guard
  /// for why this can't just wait on the stream to catch up.
  final _pendingDeleteIds = <int>{};

  @override
  void initState() {
    super.initState();
    // Lazy backstop - see this class's own doc comment above. Safe on every
    // visit: generateDueTransactions is a cheap no-op once nothing is due.
    ref.read(recurringRuleRepositoryProvider).generateDueTransactions();
  }

  void _openSheet({RecurringRule? editing}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RecurringFormSheet(editing: editing),
    );
  }

  void _deleteRule(RecurringRule rule) {
    setState(() => _pendingDeleteIds.add(rule.id));
    ref.read(recurringRuleRepositoryProvider).deleteRecurringRule(rule.id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rulesAsync = ref.watch(recurringRulesProvider);
    final categoriesAsync = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Recurring entries')),
      body: SafeArea(
        child: rulesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Center(
            child: Text(
              'Could not load recurring entries',
              style: TextStyle(color: colors.crit),
            ),
          ),
          data: (rawRules) {
            final rules = rawRules
                .where((r) => !_pendingDeleteIds.contains(r.id))
                .toList();
            final categoriesById = {
              for (final c in categoriesAsync.value ?? const <Category>[])
                c.id: c,
            };

            return ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              children: [
                const SuggestedSubscriptionsSection(),
                if (rules.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: EmptyState(
                        icon: Icons.autorenew_rounded,
                        title: 'No recurring entries yet',
                        subtitle:
                            'Rent, subscriptions and other repeating entries will show up here.',
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < rules.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        color: colors.line2,
                        indent: 16,
                        endIndent: 16,
                      ),
                    _RecurringRuleRow(
                      rule: rules[i],
                      category: categoriesById[rules[i].categoryId],
                      onTap: () => _openSheet(editing: rules[i]),
                      onDelete: () => _deleteRule(rules[i]),
                    ),
                  ],
                const SizedBox(height: 12),
                _AddRecurringButton(onTap: () => _openSheet()),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Wraps the row content with swipe-to-delete (left swipe reveals a red
/// delete affordance; releasing past the threshold asks for confirmation
/// before actually removing it) - same pattern as transactions_screen.dart's
/// _DismissibleTxnRow, minus that screen's extra card/border chrome since
/// this list is a flat divided ListTile list instead.
class _RecurringRuleRow extends ConsumerWidget {
  final RecurringRule rule;
  final Category? category;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _RecurringRuleRow({
    required this.rule,
    required this.category,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final visual = category != null
        ? categoryVisual(category!, colors)
        : CategoryVisual(color: colors.categories.other, icon: Icons.category);
    final title = rule.payee?.trim().isNotEmpty == true
        ? rule.payee!
        : (category?.name ?? 'Recurring entry');

    return Dismissible(
      key: ValueKey('recurring-${rule.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => showConfirmDialog(
        context,
        title: recurringDeleteConfirmTitle,
        message: recurringDeleteConfirmMessage,
      ),
      onUpdate: (details) {
        if (details.reached && !details.previousReached) Haptics.light();
      },
      onDismissed: (_) {
        Haptics.medium();
        onDelete();
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        color: colors.critSoft,
        child: Icon(Icons.delete_outline, color: colors.crit),
      ),
      child: Opacity(
        opacity: rule.active ? 1 : 0.5,
        child: ListTile(
          onTap: onTap,
          leading: CategoryIconBubble(icon: visual.icon, color: visual.color),
          title: Text(
            title,
            style: TextStyle(fontWeight: FontWeight.w700, color: colors.ink),
          ),
          subtitle: Text(
            '${frequencyLabel(rule.frequency, rule.interval)} · next ${formatDayLabel(rule.nextRunAt)}',
            style: TextStyle(fontSize: 12, color: colors.ink3),
          ),
          trailing: Text(
            formatRupees(rule.amountPaise, currency: currency),
            style: tabularFigures(
              TextStyle(fontWeight: FontWeight.w800, color: colors.ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddRecurringButton extends StatelessWidget {
  final VoidCallback onTap;

  const _AddRecurringButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const ValueKey('recurring-add-btn'),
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
                '+ Add recurring',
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
