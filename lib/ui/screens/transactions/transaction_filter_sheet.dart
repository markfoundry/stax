import 'package:flutter/material.dart';
import 'package:stax/data/local/app_database.dart';

import '../../theme/app_theme.dart';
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

  static String _rupeesText(int? paise) =>
      paise == null ? '' : (paise ~/ 100).toString();

  static int? _paiseFrom(String text) {
    final rupees = int.tryParse(text.trim());
    return rupees == null ? null : rupees * 100;
  }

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
    if (picked != null) setState(() => _dateRange = picked);
  }

  void _apply() {
    Navigator.of(context).pop(
      TransactionFilters(
        categoryIds: _categoryIds,
        accountIds: _accountIds,
        tagIds: _tagIds,
        type: widget.initial.type,
        dateRange: _dateRange,
        minAmountPaise: _paiseFrom(_minController.text),
        maxAmountPaise: _paiseFrom(_maxController.text),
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
                      controller: _minController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: 'Min',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _maxController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: 'Max',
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
