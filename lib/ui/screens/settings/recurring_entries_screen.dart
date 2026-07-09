import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/formatters.dart';
import '../../widgets/category_icon_bubble.dart';

/// Recurring entries list, reached from Settings. Nothing creates
/// [RecurringRule] rows yet (no add-rule flow exists), so this is a real
/// list backed by [recurringRulesProvider] that's simply empty today - it
/// picks up rows the moment that flow (or `generateDueTransactions`) ships,
/// with no further wiring needed.
class RecurringEntriesScreen extends ConsumerWidget {
  const RecurringEntriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final rulesAsync = ref.watch(recurringRulesProvider);
    final categoriesAsync = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Recurring entries')),
      body: SafeArea(
        child: rulesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Center(
            child: Text('Could not load recurring entries', style: TextStyle(color: colors.crit)),
          ),
          data: (rules) {
            if (rules.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(color: colors.card2, shape: BoxShape.circle),
                        child: Icon(Icons.autorenew_rounded, size: 24, color: colors.ink3),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No recurring entries yet',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: colors.ink),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Rent, subscriptions and other repeating entries will show up here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.ink3),
                      ),
                    ],
                  ),
                ),
              );
            }

            final categoriesById = {
              for (final c in categoriesAsync.value ?? const <Category>[]) c.id: c,
            };

            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              itemCount: rules.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: colors.line2, indent: 16, endIndent: 16),
              itemBuilder: (context, i) {
                final rule = rules[i];
                final category = categoriesById[rule.categoryId];
                final visual = category != null
                    ? categoryVisual(category, colors)
                    : CategoryVisual(color: colors.categories.other, icon: Icons.category);
                final title = rule.payee?.trim().isNotEmpty == true
                    ? rule.payee!
                    : (category?.name ?? 'Recurring entry');

                return Opacity(
                  opacity: rule.active ? 1 : 0.5,
                  child: ListTile(
                    leading: CategoryIconBubble(icon: visual.icon, color: visual.color),
                    title: Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: colors.ink)),
                    subtitle: Text(
                      '${_frequencyLabel(rule.frequency, rule.interval)} · next ${formatDayLabel(rule.nextRunAt)}',
                      style: TextStyle(fontSize: 12, color: colors.ink3),
                    ),
                    trailing: Text(
                      formatRupees(rule.amountPaise),
                      style: tabularFigures(TextStyle(fontWeight: FontWeight.w800, color: colors.ink)),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

String _frequencyLabel(RecurringFrequency frequency, int interval) {
  final unit = switch (frequency) {
    RecurringFrequency.daily => 'day',
    RecurringFrequency.weekly => 'week',
    RecurringFrequency.monthly => 'month',
    RecurringFrequency.yearly => 'year',
  };
  return interval <= 1 ? 'Every $unit' : 'Every $interval ${unit}s';
}
