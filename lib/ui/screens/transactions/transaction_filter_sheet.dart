import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/utils/money_parse.dart';

import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import 'transaction_filters.dart';

/// Opens the advanced-filter bottom sheet seeded with [current], and returns
/// the chosen [TransactionFilters] (or null if dismissed without applying).
Future<TransactionFilters?> showTransactionFilterSheet(
  BuildContext context, {
  required TransactionFilters current,
  required List<Category> categories,
  required List<Account> accounts,
  required List<Tag> tags,
}) {
  return showModalBottomSheet<TransactionFilters>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _FilterSheet(
      initial: current,
      categories: categories,
      accounts: accounts,
      tags: tags,
    ),
  );
}

/// One amount field of the filter sheet, in paise. A blank field is valid and
/// means no constraint; text that isn't an amount is invalid, so Apply can
/// refuse it instead of silently dropping it. A zero minimum constrains
/// nothing, so it reads as no minimum.
({int? paise, bool valid}) parseFilterAmount(
  String text, {
  bool isMin = false,
}) {
  if (text.trim().isEmpty) return (paise: null, valid: true);
  final paise = parseMoneyToMinorUnits(text);
  if (paise == null) return (paise: null, valid: false);
  return (paise: isMin && paise == 0 ? null : paise, valid: true);
}

class _FilterSheet extends StatefulWidget {
  final TransactionFilters initial;
  final List<Category> categories;
  final List<Account> accounts;
  final List<Tag> tags;

  const _FilterSheet({
    required this.initial,
    required this.categories,
    required this.accounts,
    required this.tags,
  });

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late Set<int> _categoryIds = {...widget.initial.categoryIds};
  late Set<int> _accountIds = {...widget.initial.accountIds};
  late Set<int> _tagIds = {...widget.initial.tagIds};
  late DateTimeRange? _dateRange = widget.initial.dateRange;
  late final _minController = TextEditingController(
    text: _rupeesText(widget.initial.minAmountPaise),
  );
  late final _maxController = TextEditingController(
    text: _rupeesText(widget.initial.maxAmountPaise),
  );

  String? _minError;
  String? _maxError;

  static String _rupeesText(int? paise) =>
      paise == null ? '' : formatAmountInput(paise);

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  void _clearAll() {
    setState(() {
      _categoryIds = {};
      _accountIds = {};
      _tagIds = {};
      _dateRange = null;
      _minController.clear();
      _maxController.clear();
      _minError = null;
      _maxError = null;
    });
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _dateRange,
    );
    if (picked != null && mounted) setState(() => _dateRange = picked);
  }

  void _apply() {
    final min = parseFilterAmount(_minController.text, isMin: true);
    final max = parseFilterAmount(_maxController.text);
    final minError = min.valid ? null : 'Enter an amount';
    final maxError = max.valid
        ? (min.paise != null && max.paise != null && max.paise! < min.paise!
              ? 'Max is below min'
              : null)
        : 'Enter an amount';
    if (minError != null || maxError != null) {
      setState(() {
        _minError = minError;
        _maxError = maxError;
      });
      return;
    }
    Navigator.of(context).pop(
      TransactionFilters(
        categoryIds: _categoryIds,
        accountIds: _accountIds,
        tagIds: _tagIds,
        type: widget.initial.type,
        dateRange: _dateRange,
        minAmountPaise: min.paise,
        maxAmountPaise: max.paise,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Filters',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                  TextButton(
                    onPressed: _clearAll,
                    child: const Text('Clear all'),
                  ),
                ],
              ),
              if (widget.categories.isNotEmpty) ...[
                _label('Categories'),
                _chips(
                  widget.categories.map((c) => (c.id, c.name)),
                  _categoryIds,
                ),
              ],
              if (widget.accounts.isNotEmpty) ...[
                _label('Accounts'),
                _chips(widget.accounts.map((a) => (a.id, a.name)), _accountIds),
              ],
              if (widget.tags.isNotEmpty) ...[
                _label('Tags'),
                _chips(widget.tags.map((t) => (t.id, t.name)), _tagIds),
              ],
              _label('Date range'),
              OutlinedButton.icon(
                onPressed: _pickDateRange,
                icon: const Icon(Icons.date_range, size: 18),
                label: Text(
                  _dateRange == null
                      ? 'Any dates'
                      : '${_dateRange!.start.day}/${_dateRange!.start.month} - ${_dateRange!.end.day}/${_dateRange!.end.month}',
                ),
              ),
              _label('Amount range'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('filter-min-field'),
                      controller: _minController,
                      onChanged: (_) => setState(() => _minError = null),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(amountInputPattern),
                      ],
                      decoration: InputDecoration(
                        hintText: 'Min',
                        errorText: _minError,
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('filter-max-field'),
                      controller: _maxController,
                      onChanged: (_) => setState(() => _maxError = null),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(amountInputPattern),
                      ],
                      decoration: InputDecoration(
                        hintText: 'Max',
                        errorText: _maxError,
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('filter-apply-btn'),
                  onPressed: _apply,
                  child: const Text('Apply filters'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: context.colors.ink3,
        letterSpacing: 0.2,
      ),
    ),
  );

  Widget _chips(Iterable<(int, String)> items, Set<int> selected) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (id, name) in items)
        FilterChip(
          label: Text(name),
          selected: selected.contains(id),
          onSelected: (on) => setState(() {
            if (on) {
              selected.add(id);
            } else {
              selected.remove(id);
            }
          }),
        ),
    ],
  );
}
