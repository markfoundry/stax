import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/subscription_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../settings/recurring_entries_screen.dart';

/// "N possible subscriptions" on Home, linking to the suggestions on
/// Recurring entries. Hidden when there are none, and for 14 days after the
/// user dismisses it.
class SubscriptionSuggestionsRow extends ConsumerWidget {
  const SubscriptionSuggestionsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(subscriptionCandidatesProvider).length;
    final prefs = ref.watch(subscriptionPrefsProvider).value;
    if (count == 0 || prefs == null || prefs.homeRowHiddenAt(DateTime.now())) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final label = count == 1
        ? '1 possible subscription'
        : '$count possible subscriptions';
    final radius = BorderRadius.circular(AppRadius.control);

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: colors.brandSoft,
        borderRadius: radius,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: '$label, review in recurring entries',
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('home-subscription-row-btn'),
                  borderRadius: radius,
                  onTap: () {
                    Haptics.light();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RecurringEntriesScreen(),
                      ),
                    );
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 14),
                      child: Row(
                        children: [
                          Icon(
                            Icons.autorenew_rounded,
                            size: 20,
                            color: colors.ink,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.secondary.copyWith(
                                color: colors.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Review',
                            style: AppType.caption.copyWith(color: colors.ink2),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: colors.ink2,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('home-subscription-row-dismiss-btn'),
              tooltip: 'Hide for 14 days',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.close, size: 18, color: colors.ink2),
              onPressed: () {
                Haptics.light();
                ref
                    .read(subscriptionPrefsProvider.notifier)
                    .hideHomeRow(DateTime.now());
              },
            ),
          ],
        ),
      ),
    );
  }
}
