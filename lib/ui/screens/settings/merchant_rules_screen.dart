import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../data/local/enums.dart';
import '../../../state/capture_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/empty_state.dart';

/// Settings > Auto-capture > Merchant rules: what Stax learned per merchant
/// (category with optional auto-add, or always skip). Toggle or forget.
class MerchantRulesScreen extends ConsumerWidget {
  const MerchantRulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(merchantRulesProvider).value;
    final categories = {
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        c.id: c.name,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Merchant rules')),
      body: SafeArea(
        child: switch (rules) {
          null => const SizedBox.shrink(),
          [] => const EmptyState(
            icon: Icons.rule_outlined,
            title: 'No merchant rules yet',
            subtitle:
                'Adding a capture teaches its category. Not a transaction '
                'teaches Stax to skip that merchant.',
          ),
          _ => ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              for (final rule in rules)
                _RuleTile(
                  key: ValueKey('merchant-rule-${rule.merchantKey}'),
                  rule: rule,
                  category: categories[rule.categoryId],
                ),
            ],
          ),
        },
      ),
    );
  }
}

class _RuleTile extends ConsumerWidget {
  const _RuleTile({super.key, required this.rule, required this.category});

  final MerchantRule rule;
  final String? category;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Forget ${rule.merchantKey}?',
      message: 'Its next alert waits in To review again.',
      confirmLabel: 'Forget',
    );
    if (!ok) return;
    Haptics.selection();
    await ref.read(captureServiceProvider).deleteRule(rule.merchantKey);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final ignore = rule.kind == MerchantRuleKind.ignore;
    final subtitle = ignore
        ? 'Always skipped'
        : [
            category ?? 'No category',
            if (rule.trustedSender case final sender?) 'trusted from $sender',
          ].join(', ');
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 4),
      minTileHeight: 56,
      title: Text(
        rule.merchantKey,
        style: AppType.body.copyWith(color: colors.ink),
      ),
      subtitle: Text(
        subtitle,
        style: AppType.caption.copyWith(color: colors.ink2),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!ignore)
            Semantics(
              label: 'Auto-add ${rule.merchantKey}',
              child: Switch(
                key: ValueKey('merchant-rule-autoadd-${rule.merchantKey}'),
                value: rule.autoAdd,
                activeThumbColor: colors.brand,
                activeTrackColor: colors.brandSoft,
                onChanged: (on) {
                  Haptics.selection();
                  ref
                      .read(captureServiceProvider)
                      .setAutoAdd(rule.merchantKey, on);
                },
              ),
            ),
          IconButton(
            key: ValueKey('merchant-rule-delete-${rule.merchantKey}'),
            tooltip: 'Forget ${rule.merchantKey}',
            icon: Icon(Icons.delete_outline, color: colors.ink2),
            onPressed: () => _delete(context, ref),
          ),
        ],
      ),
    );
  }
}
