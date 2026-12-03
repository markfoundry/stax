import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/utils/money_parse.dart';

import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/goal_visuals.dart';
import '../../utils/formatters.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/close_guard.dart';
import '../../widgets/primary_pill_button.dart';
import '../../theme/motion.dart';

enum _AmountMode { add, setTotal }

/// Puts money toward [goal] - either adds a delta via
/// [SavingsGoalRepository.addToSaved], or overwrites its saved-so-far total
/// directly via `updateGoal`. A segmented toggle switches between the two,
/// same visual language as the app's other segmented controls (e.g.
/// categories_screen.dart's `_KindSegmented`).
class AddToSavingsSheet extends ConsumerStatefulWidget {
  final SavingsGoal goal;

  const AddToSavingsSheet({super.key, required this.goal});

  @override
  ConsumerState<AddToSavingsSheet> createState() => _AddToSavingsSheetState();
}

class _AddToSavingsSheetState extends ConsumerState<AddToSavingsSheet> {
  late final TextEditingController _amountController;
  _AmountMode _mode = _AmountMode.add;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    Haptics.warning();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _setMode(_AmountMode mode) {
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      _amountController.text = mode == _AmountMode.setTotal
          ? formatAmountInput(widget.goal.savedPaise)
          : '';
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final amountPaise = parseMoneyToMinorUnits(_amountController.text);
    final valid =
        amountPaise != null &&
        (_mode == _AmountMode.add ? amountPaise > 0 : amountPaise >= 0);
    if (!valid) {
      _showMessage(
        _mode == _AmountMode.add
            ? 'Enter a valid amount'
            : 'Enter a valid saved amount',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final repo = ref.read(savingsGoalRepositoryProvider);
      if (_mode == _AmountMode.add) {
        await repo.addToSaved(widget.goal.id, amountPaise);
      } else {
        await repo.updateGoal(
          widget.goal.id,
          SavingsGoalsCompanion(savedPaise: Value(amountPaise)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.success();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) =>
      CloseGuard(blocked: _saving, child: _buildSheet(context));

  Widget _buildSheet(BuildContext context) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final goal = widget.goal;
    final visual = goalVisual(goal, colors);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryIconBubble(
                    icon: visual.icon,
                    color: visual.color,
                    size: 34,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add to savings',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: colors.ink,
                          ),
                        ),
                        Text(
                          '${goal.name} · ${formatRupees(goal.savedPaise, currency: currency)} saved so far',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.ink3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _AmountModeSegmented(mode: _mode, onChanged: _setMode),
              const SizedBox(height: 16),
              Text(
                _mode == _AmountMode.add ? 'AMOUNT TO ADD' : 'NEW SAVED AMOUNT',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: colors.ink3,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('goal-amount-field'),
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(amountInputPattern),
                ],
                style: tabularFigures(
                  TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
                decoration: InputDecoration(prefixText: '${currency.symbol} '),
              ),
              const SizedBox(height: 20),
              PrimaryPillButton(
                key: const ValueKey('goal-amount-save-btn'),
                label: _mode == _AmountMode.add
                    ? 'Add to savings'
                    : 'Save amount',
                loading: _saving,
                onTap: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmountModeSegmented extends StatelessWidget {
  final _AmountMode mode;
  final ValueChanged<_AmountMode> onChanged;

  const _AmountModeSegmented({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget segment(_AmountMode value, String label) {
      final selected = mode == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.brand : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? colors.brandOn : colors.ink2,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          segment(_AmountMode.add, 'Add money'),
          segment(_AmountMode.setTotal, 'Set total'),
        ],
      ),
    );
  }
}
