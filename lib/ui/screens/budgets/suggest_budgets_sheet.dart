import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/services/budget_suggestions.dart';

import '../../../state/budget_suggestion_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../utils/spoken_amount.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/primary_pill_button.dart';
import '../../theme/motion.dart';

/// Opens the Suggest budgets sheet for [month]: category budgets worked out
/// from the last few complete months, each one a checkbox, saved on confirm.
Future<void> showSuggestBudgetsSheet(
  BuildContext context, {
  required MonthKey month,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SuggestBudgetsSheet(month: month),
  );
}

class SuggestBudgetsSheet extends ConsumerStatefulWidget {
  final MonthKey month;

  const SuggestBudgetsSheet({super.key, required this.month});

  @override
  ConsumerState<SuggestBudgetsSheet> createState() =>
      _SuggestBudgetsSheetState();
}

class _SuggestBudgetsSheetState extends ConsumerState<SuggestBudgetsSheet> {
  /// Everything starts ticked; this holds the ones the user unticked.
  final _unticked = <int>{};
  bool _saving = false;

  void _toggle(int categoryId) => setState(() {
    if (!_unticked.remove(categoryId)) _unticked.add(categoryId);
  });

  Future<void> _save(List<BudgetSuggestion> chosen) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final db = ref.read(databaseProvider);
    final budgets = ref.read(budgetRepositoryProvider);

    setState(() => _saving = true);
    try {
      // All or none: a failure part way leaves no half-added set.
      await db.transaction(() async {
        for (final s in chosen) {
          await budgets.setForMonth(
            categoryId: s.categoryId,
            year: widget.month.year,
            month: widget.month.month,
            amountPaise: s.suggestedPaise,
          );
        }
      });
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      Haptics.error();
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save those budgets')),
      );
      return;
    }
    Haptics.success();
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          chosen.length == 1
              ? 'Added 1 budget'
              : 'Added ${chosen.length} budgets',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final async = ref.watch(budgetSuggestionsProvider(widget.month));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Suggest budgets',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: colors.ink,
              ),
            ),
            const SizedBox(height: 4),
            async.when(
              loading: () => const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, st) => SizedBox(
                height: 90,
                child: Center(
                  child: Text(
                    'Could not work out suggestions',
                    style: TextStyle(color: colors.crit),
                  ),
                ),
              ),
              data: (result) {
                if (result.suggestions.isEmpty) {
                  return _NothingToSuggest(
                    hasHistory: result.monthsUsed > 0,
                    onClose: () => Navigator.of(context).pop(),
                  );
                }
                final chosen = [
                  for (final s in result.suggestions)
                    if (!_unticked.contains(s.categoryId)) s,
                ];
                return Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _basis(result.monthsUsed, currency),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.ink3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final s in result.suggestions)
                              _SuggestionRow(
                                key: ValueKey('suggest-row-${s.categoryId}'),
                                suggestion: s,
                                selected: !_unticked.contains(s.categoryId),
                                currency: currency,
                                onToggle: () => _toggle(s.categoryId),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PrimaryPillButton(
                        label: chosen.isEmpty
                            ? 'Pick at least one'
                            : (chosen.length == 1
                                  ? 'Add 1 budget'
                                  : 'Add ${chosen.length} budgets'),
                        loading: _saving,
                        onTap: chosen.isEmpty ? null : () => _save(chosen),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  String _basis(int months, Currency currency) {
    final span = months == 1 ? 'last full month' : 'last $months full months';
    final step = formatRupees(suggestionStepPaise, currency: currency);
    return 'Average monthly spend over your $span, rounded up to $step.';
  }
}

class _NothingToSuggest extends StatelessWidget {
  final bool hasHistory;
  final VoidCallback onClose;

  const _NothingToSuggest({required this.hasHistory, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasHistory
                ? 'Nothing to suggest right now'
                : 'Not enough history yet',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasHistory
                ? 'Every category you spend on already has a budget, or '
                      'spends too little to need one.'
                : 'Suggestions come from a full month of expenses. Add a '
                      'few and check back next month, or set a budget '
                      'yourself.',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
          const SizedBox(height: 16),
          PrimaryPillButton(label: 'Got it', loading: false, onTap: onClose),
        ],
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  final BudgetSuggestion suggestion;
  final bool selected;
  final Currency currency;
  final VoidCallback onToggle;

  const _SuggestionRow({
    super.key,
    required this.suggestion,
    required this.selected,
    required this.currency,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = categoryVisualForNameAndColor(
      suggestion.categoryName,
      suggestion.categoryColor,
      colors,
    );
    final average = formatRupees(suggestion.averagePaise, currency: currency);
    final suggested = formatRupees(
      suggestion.suggestedPaise,
      currency: currency,
    );

    return Semantics(
      container: true,
      checked: selected,
      label:
          '${suggestion.categoryName}, suggested budget '
          '${spokenAmount(suggestion.suggestedPaise, currency: currency)} a '
          'month, averaging '
          '${spokenAmount(suggestion.averagePaise, currency: currency)}',
      onTap: onToggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              // A 48dp box around the 24dp checkbox; the whole row toggles.
              ExcludeSemantics(
                child: IgnorePointer(
                  child: Checkbox(
                    value: selected,
                    onChanged: (_) {},
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              CategoryIconBubble(
                icon: visual.icon,
                color: visual.color,
                size: 34,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      suggestion.categoryName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                      ),
                    ),
                    Text(
                      'avg $average a month',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.ink3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                suggested,
                style: tabularFigures(
                  TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
