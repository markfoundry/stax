import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/utils/money_parse.dart';

import '../../../state/database_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/formatters.dart';
import '../../widgets/close_guard.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/pressable_scale.dart';
import '../../theme/motion.dart';

/// Create or edit a [RecurringRule], backed directly by
/// [RecurringRuleRepository]. Mirrors CategoryFormSheet/BudgetFormSheet's
/// bottom-sheet form pattern (categories_screen.dart, budgets_screen.dart).
class RecurringFormSheet extends ConsumerStatefulWidget {
  final RecurringRule? editing;

  const RecurringFormSheet({super.key, this.editing});

  @override
  ConsumerState<RecurringFormSheet> createState() => _RecurringFormSheetState();
}

class _RecurringFormSheetState extends ConsumerState<RecurringFormSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _payeeController;

  TransactionType _type = TransactionType.expense;
  int? _categoryId;
  RecurringFrequency _frequency = RecurringFrequency.monthly;
  int _interval = 1;
  late DateTime _nextRunAt;
  DateTime? _endAt;
  bool _active = true;
  bool _saving = false;
  // Plain flag, set before the confirm dialog's await: two taps in one frame
  // would otherwise open two dialogs, and a double confirm pops twice.
  bool _confirmingDelete = false;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    final now = DateTime.now();
    _nextRunAt = editing?.nextRunAt ?? DateTime(now.year, now.month, now.day);
    _amountController = TextEditingController(
      text: editing == null ? '' : formatAmountInput(editing.amountPaise),
    );
    _payeeController = TextEditingController(text: editing?.payee ?? '');
    if (editing != null) {
      _type = editing.type;
      _categoryId = editing.categoryId;
      _frequency = editing.frequency;
      _interval = editing.interval;
      _endAt = editing.endAt;
      _active = editing.active;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _payeeController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    Haptics.warning();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Categories usable for [_type] - mirrors AddScreen's identical guard so
  /// an off-kind category can never be selected here either.
  List<Category> _categoriesForType(List<Category> categories) {
    final wantedKind = _type == TransactionType.expense
        ? CategoryKind.expense
        : CategoryKind.income;
    return [
      for (final c in categories)
        if (c.kind == CategoryKind.both || c.kind == wantedKind) c,
    ];
  }

  int? _firstValidCategory(List<Category> categories) {
    final matching = _categoriesForType(categories);
    return matching.isEmpty ? null : matching.first.id;
  }

  Future<void> _pickDate({required bool isEnd}) async {
    final initial = isEnd ? (_endAt ?? _nextRunAt) : _nextRunAt;
    final firstDate = isEnd ? _nextRunAt : DateTime(2020);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isEnd) {
        _endAt = picked;
      } else {
        _nextRunAt = picked;
        // Keep a previously-set end date from ending up before the new
        // start date - the end picker itself also floors at _nextRunAt.
        if (_endAt != null && _endAt!.isBefore(picked)) _endAt = null;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final amountPaise = parseMoneyToMinorUnits(_amountController.text);
    if (amountPaise == null || amountPaise <= 0) {
      _showMessage('Enter a valid amount');
      return;
    }

    final categories = ref.read(categoriesProvider).value ?? const <Category>[];
    final categoryId = _categoryId ?? _firstValidCategory(categories);
    if (categoryId == null) {
      _showMessage('Pick a category');
      return;
    }

    final payee = _nullIfBlank(_payeeController.text);

    setState(() => _saving = true);
    try {
      final repo = ref.read(recurringRuleRepositoryProvider);
      if (_isEditing) {
        await repo.updateRecurringRule(
          widget.editing!.id,
          RecurringRulesCompanion(
            amountPaise: Value(amountPaise),
            type: Value(_type),
            categoryId: Value(categoryId),
            payee: Value(payee),
            frequency: Value(_frequency),
            interval: Value(_interval),
            nextRunAt: Value(_nextRunAt),
            endAt: Value(_endAt),
            active: Value(_active),
          ),
        );
      } else {
        await repo.create(
          RecurringRulesCompanion.insert(
            amountPaise: amountPaise,
            type: _type,
            categoryId: categoryId,
            payee: Value(payee),
            frequency: _frequency,
            interval: Value(_interval),
            nextRunAt: _nextRunAt,
            endAt: Value(_endAt),
            active: Value(_active),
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
      title: recurringDeleteConfirmTitle,
      message: recurringDeleteConfirmMessage,
    );
    _confirmingDelete = false;
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(recurringRuleRepositoryProvider)
          .deleteRecurringRule(editing.id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.medium();
    Navigator.of(context).pop();
  }

  String? _nullIfBlank(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) =>
      CloseGuard(blocked: _saving, child: _buildSheet(context));

  Widget _buildSheet(BuildContext context) {
    final colors = context.colors;
    final categoriesAsync = ref.watch(categoriesProvider);
    final title = _isEditing ? 'Edit recurring entry' : 'Add recurring entry';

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
              _TypeSegmented(
                type: _type,
                onChanged: (t) => setState(() {
                  _type = t;
                  // The old pick may not exist in the new kind's grid at all
                  // (see _categoriesForType) - reset rather than silently
                  // saving to a hidden, off-kind category.
                  _categoryId = null;
                }),
              ),
              const SizedBox(height: 16),
              Text('AMOUNT', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('recurring-amount-field'),
                controller: _amountController,
                autofocus: !_isEditing,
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
                decoration: const InputDecoration(prefixText: '₹ '),
              ),
              const SizedBox(height: 16),
              Text('CATEGORY', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 8),
              categoriesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, st) => Text(
                  'Could not load categories',
                  style: TextStyle(color: colors.crit),
                ),
                data: (all) {
                  final eligible = _categoriesForType(all);
                  return _CategoryPickerGrid(
                    categories: eligible,
                    selectedId:
                        _categoryId ??
                        (eligible.isEmpty ? null : eligible.first.id),
                    onSelect: (id) => setState(() => _categoryId = id),
                  );
                },
              ),
              const SizedBox(height: 16),
              Text('NAME', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('recurring-payee-field'),
                controller: _payeeController,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
                decoration: const InputDecoration(
                  hintText: 'e.g. Netflix, Rent',
                ),
              ),
              const SizedBox(height: 16),
              Text('FREQUENCY', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              _FrequencySegmented(
                frequency: _frequency,
                onChanged: (f) => setState(() => _frequency = f),
              ),
              const SizedBox(height: 16),
              Text('EVERY', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              _IntervalStepper(
                interval: _interval,
                frequency: _frequency,
                onChanged: (n) => setState(() => _interval = n),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _DateField(
                      key: const ValueKey('recurring-start-date-field'),
                      label: 'START DATE',
                      date: _nextRunAt,
                      onTap: () => _pickDate(isEnd: false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _DateField(
                      key: const ValueKey('recurring-end-date-field'),
                      label: 'END DATE',
                      date: _endAt,
                      placeholder: 'Never',
                      onTap: () => _pickDate(isEnd: true),
                      onClear: _endAt == null
                          ? null
                          : () => setState(() => _endAt = null),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _ActiveToggleRow(
                active: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
              const SizedBox(height: 20),
              PressableScale(
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: colors.brand,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      key: const ValueKey('recurring-save-btn'),
                      onTap: _saving ? null : _save,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Center(
                          child: _saving
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.brandOn,
                                  ),
                                )
                              : Text(
                                  _isEditing
                                      ? 'Save changes'
                                      : 'Add recurring entry',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: colors.brandOn,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                Center(
                  child: GestureDetector(
                    key: const ValueKey('recurring-delete-link'),
                    onTap: _saving ? null : _delete,
                    child: Text(
                      'Delete recurring entry',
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

/// Shared with recurring_entries_screen.dart's swipe-to-delete confirmation,
/// so both delete entry points (this sheet's own link, and the list row's
/// swipe) read identically.
const recurringDeleteConfirmTitle = 'Delete this recurring entry?';
const recurringDeleteConfirmMessage =
    "Future transactions won't be created from it. Transactions already "
    'created are kept. This cannot be undone.';

/// "Every 2 weeks" style label for a frequency + interval - also reused by
/// recurring_entries_screen.dart's rows so the list and this form always
/// phrase a rule's cadence identically.
String frequencyLabel(RecurringFrequency frequency, int interval) {
  final unit = switch (frequency) {
    RecurringFrequency.daily => 'day',
    RecurringFrequency.weekly => 'week',
    RecurringFrequency.monthly => 'month',
    RecurringFrequency.yearly => 'year',
  };
  return interval <= 1 ? 'Every $unit' : 'Every $interval ${unit}s';
}

/// Expense/Income toggle - same visual language as add_screen.dart's
/// _TypeToggle and categories_screen.dart's _KindSegmented, just with these
/// two segments.
class _TypeSegmented extends StatelessWidget {
  final TransactionType type;
  final ValueChanged<TransactionType> onChanged;

  const _TypeSegmented({required this.type, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget segment(TransactionType value, String label) {
      final selected = type == value;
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
          segment(TransactionType.expense, 'Expense'),
          segment(TransactionType.income, 'Income'),
        ],
      ),
    );
  }
}

/// Daily/Weekly/Monthly/Yearly toggle - same segmented look as
/// [_TypeSegmented], just with four shorter-labeled segments.
class _FrequencySegmented extends StatelessWidget {
  final RecurringFrequency frequency;
  final ValueChanged<RecurringFrequency> onChanged;

  const _FrequencySegmented({required this.frequency, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget segment(RecurringFrequency value, String label) {
      final selected = frequency == value;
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
                fontSize: 12,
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
          segment(RecurringFrequency.daily, 'Daily'),
          segment(RecurringFrequency.weekly, 'Weekly'),
          segment(RecurringFrequency.monthly, 'Monthly'),
          segment(RecurringFrequency.yearly, 'Yearly'),
        ],
      ),
    );
  }
}

/// "− Every N unit(s) +" stepper for [RecurringRule.interval], floored at 1
/// (matches the table's default and how recurring_entries_screen.dart
/// already treats "interval <= 1" as the singular form).
class _IntervalStepper extends StatelessWidget {
  final int interval;
  final RecurringFrequency frequency;
  final ValueChanged<int> onChanged;

  const _IntervalStepper({
    required this.interval,
    required this.frequency,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          _StepperButton(
            icon: Icons.remove,
            onTap: interval > 1 ? () => onChanged(interval - 1) : null,
          ),
          Expanded(
            child: Center(
              child: Text(
                frequencyLabel(frequency, interval),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
              ),
            ),
          ),
          _StepperButton(icon: Icons.add, onTap: () => onChanged(interval + 1)),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _StepperButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onTap != null;
    return PressableScale(
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              icon,
              size: 18,
              color: enabled ? colors.ink2 : colors.ink3.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable "LABEL / date value" field for [RecurringRule.nextRunAt] /
/// [RecurringRule.endAt] - date-only (no time-of-day picker), since a
/// recurring rule is date-oriented rather than tied to a specific time.
class _DateField extends StatelessWidget {
  final String label;
  final DateTime? date;
  final String placeholder;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _DateField({
    super.key,
    required this.label,
    required this.date,
    this.placeholder = '',
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _sectionLabelStyle(colors)),
        const SizedBox(height: 6),
        Material(
          key: key,
          color: colors.card2,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: colors.ink2,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      date == null ? placeholder : formatDayLabel(date!),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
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
        ),
      ],
    );
  }
}

/// [RecurringRule.active] switch - lime thumb/soft-lime track on, matching
/// how a selected state reads everywhere else in the app (e.g. the category
/// grid's selected tile below).
class _ActiveToggleRow extends StatelessWidget {
  final bool active;
  final ValueChanged<bool> onChanged;

  const _ActiveToggleRow({required this.active, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Active',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: colors.ink,
              ),
            ),
          ),
          Switch(
            key: const ValueKey('recurring-active-switch'),
            value: active,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Category grid, filtered to [_RecurringFormSheetState._categoriesForType] -
/// same 4-wide tinted-circle tile layout as add_screen.dart's own category
/// grid.
class _CategoryPickerGrid extends StatelessWidget {
  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int> onSelect;

  const _CategoryPickerGrid({
    required this.categories,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (categories.isEmpty) {
      return Text(
        'No categories for this type yet',
        style: TextStyle(color: colors.ink3, fontWeight: FontWeight.w600),
      );
    }
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 9,
      crossAxisSpacing: 9,
      childAspectRatio: 0.86,
      children: [
        for (final category in categories)
          _CategoryPickerTile(
            category: category,
            selected: category.id == selectedId,
            onTap: () => onSelect(category.id),
            colors: colors,
          ),
      ],
    );
  }
}

class _CategoryPickerTile extends StatelessWidget {
  final Category category;
  final bool selected;
  final VoidCallback onTap;
  final StaxColors colors;

  const _CategoryPickerTile({
    required this.category,
    required this.selected,
    required this.onTap,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final visual = categoryVisual(category, colors);
    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: selected ? colors.brandSoft : Colors.transparent,
              border: Border.all(
                color: selected ? colors.brand : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tintOnCard(visual.color, colors.card),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(visual.icon, size: 19, color: visual.color),
                ),
                const SizedBox(height: 5),
                Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? colors.brand : colors.ink2,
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
