import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/receipt_scan/ocr_service.dart';
import 'package:stax/services/receipt_scan/parsed_receipt.dart';
import 'package:stax/services/receipt_scan/receipt_draft_builder.dart';
import 'package:stax/services/receipt_scan/receipt_parser.dart';

import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/pressable_scale.dart';

/// Full-screen "New entry" / "Edit" route (pushed from the bottom nav's Add
/// button, or by tapping a transaction row on the Transactions screen - not
/// a persistent tab, it has its own close button, matching the wireframe).
///
/// With [editing] null this creates via TransactionRepository.create, same
/// as always. With [editing] set, every field is pre-filled from that
/// transaction, Save calls TransactionRepository.updateTransaction instead,
/// and a Delete action (with confirmation) calls
/// TransactionRepository.deleteTransaction. Every screen watching a
/// transactions stream picks either kind of write up on its own thanks to
/// drift's table-change tracking.
class AddScreen extends ConsumerStatefulWidget {
  final Transaction? editing;

  /// Prefilled values from a scanned or shared receipt - ignored once
  /// [editing] is set, since editing an existing transaction always wins.
  final ParsedReceipt? prefill;

  const AddScreen({super.key, this.editing, this.prefill})
    : assert(
        editing == null || prefill == null,
        'pass editing or prefill, not both',
      );

  @override
  ConsumerState<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends ConsumerState<AddScreen> {
  final _amountController = TextEditingController();
  final _payeeController = TextEditingController();
  final _noteController = TextEditingController();

  TransactionType _type = TransactionType.expense;
  int? _selectedCategoryId;
  int? _selectedAccountId;
  DateTime _occurredAt = DateTime.now();
  bool _saving = false;
  bool _accountTouched = false;
  bool _scanning = false;

  /// Category keyword guessed by a scan/share prefill, resolved against the
  /// real category list at read-time (see [_resolvedCategoryId]) rather
  /// than eagerly, since categories may still be loading when this screen
  /// first mounts.
  String? _categoryGuess;
  TransactionSource _source = TransactionSource.manual;
  String? _receiptPath;

  final _ocr = OcrService();

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing != null) {
      _amountController.text = _formatAmountInput(editing.amountPaise);
      _payeeController.text = editing.payee ?? '';
      _noteController.text = editing.note ?? '';
      _type = editing.type;
      _selectedCategoryId = editing.categoryId;
      _selectedAccountId = editing.accountId;
      // A real prior choice (even "no account") - not the untouched
      // default, which would otherwise show "Add an account" instead of
      // "None".
      _accountTouched = true;
      _occurredAt = editing.occurredAt;
      return;
    }
    final prefill = widget.prefill;
    if (prefill != null) _seedFromDraft(prefill);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _payeeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// Applies a [ParsedReceipt] onto the current field values - used both
  /// from [initState] (share/cold-start prefill) and after the "Scan
  /// receipt" button OCRs an image on an already-open screen. Every field
  /// stays a best-effort suggestion the user can still edit before saving.
  void _seedFromDraft(ParsedReceipt draft) {
    _type = draft.type;
    // A non-INR amount can't be converted - leave it blank rather than
    // prefill a number in the wrong currency that looks plausible but isn't.
    final isInrOrUnknown =
        draft.currencyCode == null || draft.currencyCode == 'INR';
    if (draft.amountPaise != null && isInrOrUnknown) {
      _amountController.text = _formatAmountInput(draft.amountPaise!);
    } else if (!isInrOrUnknown) {
      _noteController.text =
          'Receipt shows ${draft.currencyCode} - enter the amount manually';
    }
    if (draft.payee != null) _payeeController.text = draft.payee!;
    if (draft.occurredAt != null) _occurredAt = draft.occurredAt!;
    _categoryGuess = draft.categoryGuess;
    _source = draft.source;
    _receiptPath = draft.receiptPath;
  }

  /// Resolves the effective category: an explicit user pick always wins,
  /// then the scan/share guess (if it matches a real category for [_type]),
  /// then the generic default.
  int? _resolvedCategoryId(List<Category> categories) {
    final selected = _selectedCategoryId;
    if (selected != null) return selected;
    final guessed = resolveCategoryId(
      _categoryGuess,
      _categoriesForType(categories),
    );
    return guessed ?? _firstValidCategory(categories);
  }

  Future<void> _scanReceipt() async {
    final source = await _pickImageSource();
    if (source == null || !mounted) return;
    final picked = await ImagePicker().pickImage(source: source);
    if (picked == null || !mounted) return;

    setState(() => _scanning = true);
    try {
      final draft = await buildDraftFromImage(
        picked.path,
        ocr: _ocr,
        source: TransactionSource.scan,
      );
      if (mounted) setState(() => _seedFromDraft(draft));
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Could not read that receipt - enter the details manually',
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<ImageSource?> _pickImageSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (!mounted) return;
    setState(() {
      _occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? _occurredAt.hour,
        time?.minute ?? _occurredAt.minute,
      );
    });
  }

  Future<void> _pickAccount(List<Account> accounts) async {
    final selected = await showModalBottomSheet<int?>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Account',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                ),
              ),
              ListTile(
                title: const Text('None'),
                trailing: _selectedAccountId == null
                    ? Icon(Icons.check, color: colors.brand)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(),
              ),
              for (final account in accounts)
                ListTile(
                  title: Text(account.name),
                  trailing: _selectedAccountId == account.id
                      ? Icon(Icons.check, color: colors.brand)
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(account.id),
                ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    setState(() {
      _selectedAccountId = selected;
      _accountTouched = true;
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save({required bool addAnother}) async {
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      _showMessage('Enter a valid amount');
      return;
    }

    final categories = ref.read(categoriesProvider).value ?? const [];
    final categoryId = _resolvedCategoryId(categories);
    if (categoryId == null) {
      _showMessage('Pick a category');
      return;
    }

    final amountPaise = (amount * 100).round();
    final payee = _nullIfBlank(_payeeController.text);
    final note = _nullIfBlank(_noteController.text);

    setState(() => _saving = true);
    try {
      final repo = ref.read(transactionRepositoryProvider);
      if (_isEditing) {
        await repo.updateTransaction(
          widget.editing!.id,
          TransactionsCompanion(
            amountPaise: Value(amountPaise),
            type: Value(_type),
            categoryId: Value(categoryId),
            accountId: Value(_selectedAccountId),
            payee: Value(payee),
            note: Value(note),
            occurredAt: Value(_occurredAt),
          ),
        );
      } else {
        await repo.create(
          TransactionsCompanion.insert(
            amountPaise: amountPaise,
            type: _type,
            categoryId: categoryId,
            accountId: Value(_selectedAccountId),
            payee: Value(payee),
            note: Value(note),
            occurredAt: _occurredAt,
            source: Value(_source),
            receiptPath: Value(_receiptPath),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;

    if (_isEditing) {
      Navigator.of(context).pop();
      return;
    }

    if (addAnother) {
      _amountController.clear();
      _payeeController.clear();
      _noteController.clear();
      setState(() {
        _occurredAt = DateTime.now();
        // Don't let a scan/share-originated entry's source/receipt leak
        // into the next, unrelated entry typed right after it.
        _source = TransactionSource.manual;
        _receiptPath = null;
        _categoryGuess = null;
      });
      _showMessage('Saved');
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this entry?',
      message:
          'This transaction will be permanently removed. This cannot be undone.',
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(transactionRepositoryProvider)
          .deleteTransaction(editing.id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Categories usable for [_type]: kind-agnostic ("both") categories plus
  /// ones matching the current Spend/Income toggle exactly. Backs both the
  /// category grid (so an off-kind category can't be selected) and
  /// [_firstValidCategory]'s default pick.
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

  String? _nullIfBlank(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final categoriesAsync = ref.watch(categoriesProvider);
    final accountsAsync = ref.watch(accountsProvider);
    final currency = ref.watch(activeCurrencyProvider);
    final isExpense = _type == TransactionType.expense;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(_isEditing ? 'Edit' : 'New entry'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _TypeToggle(
              type: _type,
              onChanged: (t) => setState(() {
                _type = t;
                // The previous selection may not exist in the new kind's
                // grid at all (see _categoriesForType below) - reset it
                // rather than silently saving to a hidden, off-kind category.
                _selectedCategoryId = null;
              }),
            ),
            const SizedBox(height: 14),
            _ScanReceiptStub(onTap: _scanReceipt, loading: _scanning),
            _AmountField(
              controller: _amountController,
              isExpense: isExpense,
              currency: currency,
            ),
            categoriesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, st) => Text(
                'Could not load categories',
                style: TextStyle(color: colors.crit),
              ),
              data: (categories) => _CategoryGrid(
                categories: _categoriesForType(categories),
                selectedId: _resolvedCategoryId(categories),
                onSelect: (id) => setState(() => _selectedCategoryId = id),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.line2),
              ),
              child: Column(
                children: [
                  _SettingsRow(
                    icon: Icons.calendar_today_outlined,
                    label: 'Date & time',
                    value:
                        '${formatDayLabel(_occurredAt)}, ${formatTimeOfDay(_occurredAt)}',
                    onTap: _pickDateTime,
                  ),
                  Divider(height: 1, color: colors.line2),
                  accountsAsync.when(
                    loading: () => const _SettingsRowSkeleton(),
                    error: (err, st) => const SizedBox.shrink(),
                    data: (accounts) {
                      final selectedName = _selectedAccountId == null
                          ? (_accountTouched ? 'None' : 'Add an account')
                          : accounts
                                .firstWhere((a) => a.id == _selectedAccountId)
                                .name;
                      return _SettingsRow(
                        icon: Icons.account_balance_wallet_outlined,
                        label: 'Account',
                        value: selectedName,
                        onTap: () => _pickAccount(accounts),
                      );
                    },
                  ),
                  Divider(height: 1, color: colors.line2),
                  _InlineField(
                    icon: Icons.person_outline,
                    label: 'Paid to',
                    controller: _payeeController,
                    hint: 'Add a name or place',
                  ),
                  Divider(height: 1, color: colors.line2),
                  _InlineField(
                    icon: Icons.notes_outlined,
                    label: 'Note',
                    controller: _noteController,
                    hint: 'Add a note (optional)',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _SaveButton(
              label: _isEditing
                  ? 'Save changes'
                  : (isExpense ? 'Save expense' : 'Save income'),
              saving: _saving,
              onTap: () => _save(addAnother: false),
            ),
            if (_isEditing) ...[
              const SizedBox(height: 10),
              _DeleteButton(saving: _saving, onTap: _delete),
            ] else ...[
              const SizedBox(height: 10),
              Center(
                child: GestureDetector(
                  onTap: _saving ? null : () => _save(addAnother: true),
                  child: Text(
                    'Save & add another',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colors.brand,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TypeToggle extends StatelessWidget {
  final TransactionType type;
  final ValueChanged<TransactionType> onChanged;

  const _TypeToggle({required this.type, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _Segment(
              label: 'Spend',
              selected: type == TransactionType.expense,
              onTap: () => onChanged(TransactionType.expense),
            ),
          ),
          Expanded(
            child: _Segment(
              label: 'Income',
              selected: type == TransactionType.income,
              onTap: () => onChanged(TransactionType.income),
            ),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? colors.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (selected) ...[
              Icon(Icons.check, size: 14, color: colors.brandOn),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? colors.brandOn : colors.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanReceiptStub extends StatelessWidget {
  final VoidCallback onTap;
  final bool loading;

  const _ScanReceiptStub({required this.onTap, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        onTap: loading ? null : onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: colors.brandSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colors.brand.withValues(alpha: 0.55),
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.brand,
                      ),
                    )
                  else
                    Icon(
                      Icons.document_scanner_outlined,
                      size: 17,
                      color: colors.brand,
                    ),
                  const SizedBox(width: 8),
                  Text(
                    loading ? 'Scanning receipt...' : 'Scan receipt',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: colors.brand,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'on-device OCR',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.ink3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final bool isExpense;
  final Currency currency;

  const _AmountField({
    required this.controller,
    required this.isExpense,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8, right: 2),
                child: Text(
                  currency.symbol,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.ink3,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: IntrinsicWidth(
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    textAlign: TextAlign.center,
                    cursorColor: colors.ink2,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    style: tabularFigures(
                      TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        color: colors.ink,
                      ),
                    ),
                    // border/enabledBorder/focusedBorder all set to none:
                    // the app theme's focusedBorder is a lime outline (see
                    // AppTheme's inputDecorationTheme), which otherwise still
                    // shows through here since `border` alone only sets the
                    // fallback, not the focused/enabled states themselves.
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      hintText: '0',
                    ),
                  ),
                ),
              ),
            ],
          ),
          Text(
            isExpense ? 'Amount spent' : 'Amount received',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int> onSelect;

  const _CategoryGrid({
    required this.categories,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 9,
      crossAxisSpacing: 9,
      childAspectRatio: 0.86,
      children: [
        for (final category in categories)
          _CategoryTile(
            category: category,
            selected: category.id == selectedId,
            onTap: () => onSelect(category.id),
            colors: colors,
          ),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  final Category category;
  final bool selected;
  final VoidCallback onTap;
  final StaxColors colors;

  const _CategoryTile({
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

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: colors.card2,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: colors.ink2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.ink3,
                ),
              ),
              Icon(Icons.chevron_right, size: 16, color: colors.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsRowSkeleton extends StatelessWidget {
  const _SettingsRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: SizedBox(height: 30),
    );
  }
}

class _InlineField extends StatelessWidget {
  final IconData icon;
  final String label;
  final TextEditingController controller;
  final String hint;

  const _InlineField({
    required this.icon,
    required this.label,
    required this.controller,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: colors.card2,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: colors.ink2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              textAlign: TextAlign.right,
              cursorColor: colors.ink2,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.ink,
              ),
              // See _AmountField's decoration for why every border state
              // needs to be spelled out, not just `border`.
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                hintText: hint,
                hintStyle: TextStyle(fontSize: 13, color: colors.ink3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SaveButton extends StatelessWidget {
  final String label;
  final bool saving;
  final VoidCallback onTap;

  const _SaveButton({
    required this.label,
    required this.saving,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: SizedBox(
        width: double.infinity,
        child: Material(
          color: colors.brand,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('add-save-btn'),
            onTap: saving ? null : onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (saving)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.brandOn,
                      ),
                    )
                  else ...[
                    Icon(Icons.check, size: 18, color: colors.brandOn),
                    const SizedBox(width: 8),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.brandOn,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The edit-mode destructive action: same pill shape and weight as
/// [_SaveButton] so it reads as a clear, equally-sized alternative, just in
/// the danger palette instead of the brand one.
class _DeleteButton extends StatelessWidget {
  final bool saving;
  final VoidCallback onTap;

  const _DeleteButton({required this.saving, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: SizedBox(
        width: double.infinity,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('add-delete-btn'),
            onTap: saving ? null : onTap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.crit, width: 1.5),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.delete_outline, size: 18, color: colors.crit),
                  const SizedBox(width: 8),
                  Text(
                    'Delete transaction',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: colors.crit,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Inverse of the `(amount * 100).round()` parse in [_AddScreenState._save]:
/// renders stored paise back into the same plain-decimal text the amount
/// field expects, e.g. 48000 -> "480", 1234 -> "12.34".
String _formatAmountInput(int amountPaise) {
  final rupees = amountPaise / 100;
  return rupees == rupees.truncateToDouble()
      ? rupees.truncate().toString()
      : rupees.toString();
}
