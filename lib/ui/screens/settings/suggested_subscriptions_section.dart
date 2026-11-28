import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import '../../../services/subscription_detector.dart';
import '../../../services/subscription_rules.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/subscription_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/category_icon_bubble.dart';
import 'recurring_form_sheet.dart' show frequencyLabel;

/// "Suggested from your history" at the top of Recurring entries: repeating
/// charges the detector found, each with Add as recurring or Not a
/// subscription. Renders nothing when there is nothing to suggest.
class SuggestedSubscriptionsSection extends ConsumerStatefulWidget {
  const SuggestedSubscriptionsSection({super.key});

  @override
  ConsumerState<SuggestedSubscriptionsSection> createState() =>
      _SuggestedSubscriptionsSectionState();
}

class _SuggestedSubscriptionsSectionState
    extends ConsumerState<SuggestedSubscriptionsSection> {
  /// Keys with an add in flight. Kept after success too: the card goes away
  /// once the new rule covers it, and a second tap before then must not
  /// create a second rule.
  final _busyKeys = <String>{};

  String _nameOf(SubscriptionCandidate c, Map<int, Category> categories) =>
      c.payee ?? c.note ?? categories[c.categoryId]?.name ?? 'Subscription';

  void _say(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> _add(SubscriptionCandidate c, String name) async {
    if (!_busyKeys.add(c.key)) return;
    setState(() {});
    try {
      await addSubscriptionAsRecurring(
        ref.read(recurringRuleRepositoryProvider),
        c,
      );
      Haptics.success();
      if (mounted) {
        _say('$name added. Next on ${formatDayLabel(c.nextExpectedDate)}.');
      }
    } catch (_) {
      _busyKeys.remove(c.key);
      if (mounted) {
        setState(() {});
        _say('Could not add $name. Try again.');
      }
    }
  }

  Future<void> _dismiss(SubscriptionCandidate c, String name) async {
    if (!_busyKeys.add(c.key)) return;
    final notifier = ref.read(subscriptionPrefsProvider.notifier);
    await notifier.dismiss(c.key);
    _busyKeys.remove(c.key);
    if (!mounted) return;
    _say(
      '$name hidden. It will not be suggested again.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => notifier.restore(c.key),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final candidates = ref.watch(subscriptionCandidatesProvider);
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final categories = {
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        c.id: c,
    };

    return AnimatedSize(
      duration: Motion.of(context, Motion.short),
      curve: Motion.shortCurve,
      alignment: Alignment.topCenter,
      child: candidates.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 4),
                    child: Text(
                      'Suggested from your history',
                      style: AppType.headline.copyWith(color: colors.ink),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 12),
                    child: Text(
                      'Charges that repeat every month. Nothing is added until you say so.',
                      style: AppType.secondary.copyWith(color: colors.ink3),
                    ),
                  ),
                  for (final c in candidates) ...[
                    _SuggestionCard(
                      key: ValueKey('subscription-suggestion-${c.key}'),
                      candidate: c,
                      name: _nameOf(c, categories),
                      category: categories[c.categoryId],
                      currency: currency,
                      busy: _busyKeys.contains(c.key),
                      onAdd: () => _add(c, _nameOf(c, categories)),
                      onDismiss: () => _dismiss(c, _nameOf(c, categories)),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  final SubscriptionCandidate candidate;
  final String name;
  final Category? category;
  final Currency currency;
  final bool busy;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  const _SuggestionCard({
    super.key,
    required this.candidate,
    required this.name,
    required this.category,
    required this.currency,
    required this.busy,
    required this.onAdd,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = category != null
        ? categoryVisual(category!, colors)
        : CategoryVisual(color: colors.categories.other, icon: Icons.category);
    final c = candidate;
    final cadence = frequencyLabel(RecurringFrequency.monthly, 1);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.line2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryIconBubble(icon: visual.icon, color: visual.color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.headline.copyWith(color: colors.ink),
                    ),
                    Text(
                      '$cadence · next ${formatDayLabel(c.nextExpectedDate)} · seen ${c.occurrences} times',
                      style: AppType.caption.copyWith(color: colors.ink3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatRupees(c.amountPaise, currency: currency),
                style: tabularFigures(
                  AppType.headline.copyWith(
                    color: colors.ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                key: ValueKey('subscription-suggest-add-${c.key}'),
                onPressed: busy ? null : onAdd,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  backgroundColor: colors.brand,
                  foregroundColor: colors.brandOn,
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.autorenew_rounded, size: 18),
                label: Text(
                  busy ? 'Adding' : 'Add as recurring',
                  semanticsLabel: busy
                      ? 'Adding $name'
                      : 'Add $name as recurring',
                ),
              ),
              TextButton.icon(
                key: ValueKey('subscription-suggest-dismiss-${c.key}'),
                onPressed: busy ? null : onDismiss,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: colors.ink2,
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.visibility_off_outlined, size: 18),
                label: Text(
                  'Not a subscription',
                  semanticsLabel: '$name is not a subscription',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
