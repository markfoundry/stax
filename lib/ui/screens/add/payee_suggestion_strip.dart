import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../../../state/add_suggestion_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../widgets/pressable_scale.dart';

/// A sideways row of payees from the user's own history, shown above the
/// keyboard while the payee field is being typed in: the most recent and the
/// most used, narrowed to what has been typed so far. Renders nothing when
/// there is nothing to offer. It only offers; the caller fills the form.
class PayeeSuggestionStrip extends ConsumerWidget {
  final TransactionType type;

  /// What is in the payee field now.
  final String typed;
  final ValueChanged<PayeeUse> onPick;

  const PayeeSuggestionStrip({
    super.key,
    required this.type,
    required this.typed,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(payeeHistoryProvider(type)).value;
    if (history == null) return const SizedBox.shrink();
    final suggestions = suggestPayees(history, typed);
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: Semantics(
        container: true,
        label: 'Payee suggestions',
        child: SizedBox(
          height: 64,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            // At most six chips, so every one is built up front.
            child: Row(
              children: [
                for (final use in suggestions) ...[
                  _PayeeChip(
                    key: ValueKey(
                      'add-payee-suggestion-${use.payee.toLowerCase()}',
                    ),
                    payee: use.payee,
                    onTap: () => onPick(use),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PayeeChip extends StatelessWidget {
  final String payee;
  final VoidCallback onTap;

  const _PayeeChip({super.key, required this.payee, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = StadiumBorder(side: BorderSide(color: colors.line));
    void press() {
      Haptics.selection();
      onTap();
    }

    return Semantics(
      button: true,
      label: 'Use payee, $payee',
      onTap: press,
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: colors.card,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: press,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: 48,
                minWidth: 48,
                maxWidth: 220,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history, size: 16, color: colors.ink3),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        payee,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.secondary.copyWith(
                          color: colors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
