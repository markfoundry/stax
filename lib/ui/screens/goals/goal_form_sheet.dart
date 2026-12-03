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
import '../../widgets/close_guard.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/primary_pill_button.dart';
import '../../widgets/swatch_icon_pickers.dart';
import '../../theme/motion.dart';

/// Create, edit or delete a [SavingsGoal], backed directly by
/// [SavingsGoalRepository]. Mirrors CategoryFormSheet's bottom-sheet form
/// pattern (categories_screen.dart). Saved-so-far isn't editable here - see
/// AddToSavingsSheet for that.
class GoalFormSheet extends ConsumerStatefulWidget {
  final SavingsGoal? editing;

  const GoalFormSheet({super.key, this.editing});

  @override
  ConsumerState<GoalFormSheet> createState() => _GoalFormSheetState();
}

class _GoalFormSheetState extends ConsumerState<GoalFormSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _targetController;
  late String _iconKey;
  DateTime? _deadline;
  late Color _color;
  bool _colorInitialized = false;
  bool _saving = false;
  // Plain flag, set before the confirm dialog's await: two taps in one frame
  // would otherwise open two dialogs, and a double confirm pops twice.
  bool _confirmingDelete = false;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _nameController = TextEditingController(text: editing?.name ?? '');
    _targetController = TextEditingController(
      text: editing == null ? '' : formatAmountInput(editing.targetPaise),
    );
    _iconKey = editing?.icon ?? 'savings';
    _deadline = editing?.deadline;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Deferred from initState, same reason as CategoryFormSheet's: resolving
    // an existing goal's color needs context.colors, not yet safe there.
    if (_colorInitialized) return;
    _colorInitialized = true;
    final editing = widget.editing;
    final colors = context.colors;
    _color = editing != null
        ? goalVisual(editing, colors).color
        : colors.categories.swatches.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    Haptics.warning();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickDeadline() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _deadline ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() => _deadline = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showMessage('Enter a goal name');
      return;
    }
    final targetPaise = parseMoneyToMinorUnits(_targetController.text);
    if (targetPaise == null || targetPaise <= 0) {
      _showMessage('Enter a valid target amount');
      return;
    }

    setState(() => _saving = true);
    try {
      final repo = ref.read(savingsGoalRepositoryProvider);
      if (_isEditing) {
        await repo.updateGoal(
          widget.editing!.id,
          SavingsGoalsCompanion(
            name: Value(name),
            targetPaise: Value(targetPaise),
            deadline: Value(_deadline),
            color: Value(colorToHex(_color)),
            icon: Value(_iconKey),
          ),
        );
      } else {
        await repo.create(
          SavingsGoalsCompanion.insert(
            name: name,
            targetPaise: targetPaise,
            deadline: Value(_deadline),
            color: colorToHex(_color),
            icon: _iconKey,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.success();
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null || _confirmingDelete) return;

    _confirmingDelete = true;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this goal?',
      message: 'This cannot be undone.',
    );
    _confirmingDelete = false;
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(savingsGoalRepositoryProvider).deleteGoal(editing.id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.medium();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) =>
      CloseGuard(blocked: _saving, child: _buildSheet(context));

  Widget _buildSheet(BuildContext context) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final title = _isEditing ? 'Edit goal' : 'Add goal';

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 18),
              Text('NAME', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('goal-name-field'),
                controller: _nameController,
                autofocus: !_isEditing,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
                decoration: const InputDecoration(hintText: 'e.g. New laptop'),
              ),
              const SizedBox(height: 16),
              Text('TARGET AMOUNT', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('goal-target-field'),
                controller: _targetController,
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
              const SizedBox(height: 16),
              Text('DEADLINE (OPTIONAL)', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              _DeadlineField(
                date: _deadline,
                onTap: _pickDeadline,
                onClear: _deadline == null
                    ? null
                    : () => setState(() => _deadline = null),
              ),
              const SizedBox(height: 16),
              Text('COLOR', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 8),
              ColorSwatchPicker(
                swatches: colors.categories.swatches,
                selected: _color,
                onSelected: (c) => setState(() => _color = c),
              ),
              const SizedBox(height: 16),
              Text('ICON', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 8),
              CuratedIconPicker(
                selectedKey: _iconKey,
                swatchColor: _color,
                onSelected: (key) => setState(() => _iconKey = key),
              ),
              const SizedBox(height: 20),
              PrimaryPillButton(
                key: const ValueKey('goal-save-btn'),
                label: _isEditing ? 'Save changes' : 'Add goal',
                loading: _saving,
                onTap: _save,
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                Center(
                  child: GestureDetector(
                    key: const ValueKey('goal-delete-link'),
                    onTap: _saving ? null : _delete,
                    child: Text(
                      'Delete goal',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.crit,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _sectionLabelStyle(StaxColors colors) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.4,
  color: colors.ink3,
);

/// A tappable "label / date value" field for [SavingsGoal.deadline] - date
/// only, with a clear (x) affordance when set. Same look as
/// RecurringFormSheet's own `_DateField`.
class _DeadlineField extends StatelessWidget {
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _DeadlineField({required this.date, required this.onTap, this.onClear});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.card2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const ValueKey('goal-deadline-field'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 14, color: colors.ink2),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  date == null ? 'No deadline' : formatDayLabel(date!),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: date == null ? colors.ink3 : colors.ink,
                  ),
                ),
              ),
              if (onClear != null)
                GestureDetector(
                  onTap: onClear,
                  child: Icon(Icons.close, size: 14, color: colors.ink3),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
