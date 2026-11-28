import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/receipt_scan/parsed_receipt.dart';
import 'package:stax/services/receipt_scan/receipt_parser.dart';
import 'package:stax/utils/amount_expression.dart';

import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/currency.dart';
import '../../utils/exact_money.dart';
import '../../utils/formatters.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/pressable_scale.dart';
import '../settings/tags_screen.dart';
import 'amount_pad.dart';
import 'frequent_category_chips.dart';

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

  /// The Pending capture this entry confirms: saving creates the
  /// transaction and closes the capture in one transaction.
  final int? captureId;

  /// With [captureId]: auto-add this merchant from now on.
  final bool trustMerchant;

  /// Spend or Income to start on (a widget tap's kind); ignored when
  /// [editing] or [prefill] is set. Defaults to Spend.
  final TransactionType? initialType;

  /// Category and account to start from with [prefill] (the Pending card's)
  /// or an [initialType] (a widget chip's).
  final int? prefillCategoryId;
  final int? prefillAccountId;

  const AddScreen({
    super.key,
    this.editing,
    this.prefill,
    this.captureId,
    this.trustMerchant = false,
    this.initialType,
    this.prefillCategoryId,
    this.prefillAccountId,
  }) : assert(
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
  final _amountFocus = FocusNode();
  final _payeeFocus = FocusNode();
  final _noteFocus = FocusNode();

  /// Whether the in-app amount pad is up in place of the system keyboard.
  /// It follows which field the user last chose, not raw focus: a menu or a
  /// picker taking focus for a moment must not swap the bottom bar under the
  /// user's thumb. A new entry starts on the amount; an edit starts on the
  /// plain Save bar, so the form and Delete are not buried under the pad.
  bool _amountMode = false;

  TransactionType _type = TransactionType.expense;
  int? _selectedCategoryId;
  int? _selectedAccountId;
  DateTime _occurredAt = DateTime.now();
  bool _saving = false;
  // Plain flag, set before the confirm dialog's await: two taps in one frame
  // would otherwise open two dialogs, and a double confirm pops twice.
  bool _confirmingDelete = false;
  bool _saved = false;
  bool _accountTouched = false;
  Set<int> _selectedTagIds = {};

  /// Whether [_selectedTagIds] has been seeded from the transaction being
  /// edited yet - stays false until transactionTagIdsProvider resolves (see
  /// build()), so a user's own toggles never get clobbered by a late-arriving
  /// fetch. Creating a new entry has nothing to seed, so this starts true.
  bool _tagsSeeded = false;

  /// Category keyword guessed by a share prefill, resolved against the
  /// real category list at read-time (see [_resolvedCategoryId]) rather
  /// than eagerly, since categories may still be loading when this screen
  /// first mounts.
  String? _categoryGuess;
  TransactionSource _source = TransactionSource.manual;
  String? _receiptPath;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    _amountMode = !_isEditing;
    _amountFocus.addListener(_onAmountFocusChange);
    _payeeFocus.addListener(_onTextFieldFocusChange);
    _noteFocus.addListener(_onTextFieldFocusChange);
    final editing = widget.editing;
    if (editing != null) {
      _amountController.text = formatPaiseAsInput(editing.amountPaise);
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
    _tagsSeeded = true;
    _type = widget.initialType ?? _type;
    final prefill = widget.prefill;
    if (prefill != null) _seedFromDraft(prefill);
    _selectedCategoryId = widget.prefillCategoryId;
    if (widget.prefillAccountId case final accountId?) {
      _selectedAccountId = accountId;
      _accountTouched = true;
    }
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    _payeeFocus.dispose();
    _noteFocus.dispose();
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
      _amountController.text = formatPaiseAsInput(draft.amountPaise!);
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

  /// The amount took focus: show the pad and make sure the system keyboard
  /// from a payee or note field is gone (a field with no keyboard type does
  /// not always close one that was already up).
  void _onAmountFocusChange() {
    if (!_amountFocus.hasFocus) return;
    if (!_amountMode) setState(() => _amountMode = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_amountFocus.hasFocus) return;
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide').ignore();
    });
  }

  /// Payee or note took focus: the system keyboard comes up, so the pad goes.
  void _onTextFieldFocusChange() {
    if (!(_payeeFocus.hasFocus || _noteFocus.hasFocus)) return;
    if (_amountMode) setState(() => _amountMode = false);
  }

  void _setAmountText(String text) {
    _amountController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onPadKey(String key) {
    if (key == amountEqualsKey) {
      final settled = settleAmountText(_amountController.text);
      if (settled == null) {
        Haptics.warning();
        return;
      }
      _setAmountText(settled);
      return;
    }
    _setAmountText(applyAmountKey(_amountController.text, key));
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
    // Re-entrancy guard. The Save button is disabled via `saving`, but
    // setState doesn't rebuild synchronously, so two taps landing in the
    // same frame both saw the old value and both wrote.
    if (_saving) return;

    // A sum left unevaluated ("120+45") is worked out here, so Save never
    // needs an "=" first.
    final amount = evaluateAmountExpression(_amountController.text);
    final amountPaise = amount.paise;
    if (amountPaise == null) {
      _showMessage(amountErrorMessage(amount.error!));
      return;
    }

    // Saving before the existing tags have loaded would write an empty tag
    // list over them, silently stripping every tag off the transaction.
    // The seed happens in build() once transactionTagIdsProvider resolves.
    if (_isEditing && !_tagsSeeded) {
      _showMessage('Still loading - try again in a moment');
      return;
    }

    final categories = ref.read(categoriesProvider).value ?? const [];
    final categoryId = _resolvedCategoryId(categories);
    if (categoryId == null) {
      _showMessage('Pick a category');
      return;
    }

    final payee = _nullIfBlank(_payeeController.text);
    final note = _nullIfBlank(_noteController.text);

    final tagIds = _selectedTagIds.toList();

    setState(() => _saving = true);
    try {
      final repo = ref.read(transactionRepositoryProvider);
      if (_isEditing) {
        await repo.updateTransactionWithTags(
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
          tagIds,
        );
      } else if (widget.captureId case final captureId?) {
        await ref
            .read(captureServiceProvider)
            .confirm(
              captureId,
              categoryId: categoryId,
              accountId: _selectedAccountId,
              payee: payee,
              note: note,
              amountPaise: amountPaise,
              type: _type,
              occurredAt: _occurredAt,
              tagIds: tagIds,
              trustMerchant: widget.trustMerchant,
            );
      } else {
        await repo.createWithTags(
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
          tagIds,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;

    Haptics.success();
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
        _selectedTagIds = {};
        _amountMode = true;
      });
      _amountFocus.requestFocus();
      _showMessage('Saved');
    } else {
      // The shell plays The Settle on a `true` pop; the label shows a
      // check for the close transition.
      setState(() => _saved = true);
      Navigator.of(context).pop(true);
    }
  }

  /// Opens the same create sheet Settings > Tags uses, then selects the new
  /// tag immediately - so creating a tag mid-entry doesn't cost an extra
  /// trip back to select it.
  Future<void> _createTagInline() async {
    final newTagId = await openTagSheet(context);
    if (newTagId == null || !mounted) return;
    setState(() => _selectedTagIds = {..._selectedTagIds, newTagId});
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null || _confirmingDelete) return;
    _confirmingDelete = true;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this entry?',
      message:
          'This transaction will be permanently removed. This cannot be undone.',
    );
    _confirmingDelete = false;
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
  Widget build(BuildContext context) =>
      PopScope(canPop: !_saving, child: _buildScaffold(context));

  Widget _buildScaffold(BuildContext context) {
    final colors = context.colors;
    final categoriesAsync = ref.watch(categoriesProvider);
    final accountsAsync = ref.watch(accountsProvider);
    final tagsAsync = ref.watch(tagsProvider);
    final currency = ref.watch(activeCurrencyProvider);
    final isExpense = _type == TransactionType.expense;
    // An SMS review edit saves exactly one entry, then drops the capture.
    final showAddAnother =
        !_isEditing && widget.prefill?.source != TransactionSource.sms;

    // One-time seed of the tag selection once the edited transaction's tags
    // load - see _tagsSeeded's doc comment. A plain field write (no
    // setState) is safe here: it's read straight back below, in this same
    // build.
    if (!_tagsSeeded && _isEditing) {
      final loadedTagIds = ref
          .watch(transactionTagIdsProvider(widget.editing!.id))
          .value;
      if (loadedTagIds != null) {
        _selectedTagIds = loadedTagIds.toSet();
        _tagsSeeded = true;
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(_isEditing ? 'Edit' : 'New entry'),
      ),
      body: SafeArea(
        // The bottom inset is the bottom bar's job (see _BottomActionBar),
        // not this scroll area's.
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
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
            _AmountField(
              controller: _amountController,
              focusNode: _amountFocus,
              autofocus: !_isEditing,
              isExpense: isExpense,
              currency: currency,
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4, bottom: 8),
              child: Text(
                'Category',
                style: AppType.caption.copyWith(color: colors.ink3),
              ),
            ),
            categoriesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, st) => Text(
                'Could not load categories',
                style: TextStyle(color: colors.crit),
              ),
              data: (categories) {
                final categoriesForType = _categoriesForType(categories);
                final resolvedId = _resolvedCategoryId(categories);
                final matches = categoriesForType.where(
                  (c) => c.id == resolvedId,
                );
                return _CategoryField(
                  categories: categoriesForType,
                  selected: matches.isEmpty ? null : matches.first,
                  onSelect: (id) => setState(() => _selectedCategoryId = id),
                );
              },
            ),
            if (!_isEditing)
              FrequentCategoryChips(
                type: _type,
                selectedId: _resolvedCategoryId(
                  categoriesAsync.value ?? const [],
                ),
                onSelect: (id) => setState(() => _selectedCategoryId = id),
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
                    focusNode: _payeeFocus,
                    hint: 'Add a name or place',
                  ),
                  Divider(height: 1, color: colors.line2),
                  _InlineField(
                    icon: Icons.notes_outlined,
                    label: 'Note',
                    controller: _noteController,
                    focusNode: _noteFocus,
                    hint: 'Add a note (optional)',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'Tags',
                style: AppType.caption.copyWith(color: colors.ink3),
              ),
            ),
            tagsAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (err, st) => const SizedBox.shrink(),
              data: (allTags) => _TagsField(
                allTags: allTags,
                selectedIds: _selectedTagIds,
                onToggle: (id) => setState(() {
                  final updated = {..._selectedTagIds};
                  if (!updated.remove(id)) updated.add(id);
                  _selectedTagIds = updated;
                }),
                onCreateNew: _createTagInline,
              ),
            ),
            // Save / Save & add another live in the pinned bottom bar now
            // (see bottomNavigationBar below) - Delete stays here, since
            // it's a deliberately separate, less-frequent destructive action.
            if (_isEditing) ...[
              const SizedBox(height: 18),
              _DeleteButton(saving: _saving, onTap: _delete),
            ],
          ],
        ),
      ),
      bottomNavigationBar: _KeyboardLift(
        child: TextFieldTapRegion(
          // A tap on the pad or the bar is not a tap "outside" the amount or
          // payee field, so it never drops that field's focus (web does).
          child: _amountMode
              ? _AmountPadPanel(
                  saveLabel: _isEditing ? 'Save changes' : 'Save',
                  saving: _saving,
                  saved: _saved,
                  showAddAnother: showAddAnother,
                  onKey: _onPadKey,
                  onClear: () => _setAmountText(''),
                  onSave: () => _save(addAnother: false),
                  onSaveAndAddAnother: () => _save(addAnother: true),
                )
              : _BottomActionBar(
                  saveLabel: _isEditing
                      ? 'Save changes'
                      : (isExpense ? 'Save expense' : 'Save income'),
                  saving: _saving,
                  saved: _saved,
                  showAddAnother: showAddAnother,
                  onSave: () => _save(addAnother: false),
                  onSaveAndAddAnother: () => _save(addAnother: true),
                ),
        ),
      ),
    );
  }
}

/// Keeps the bottom panel above the system keyboard. A Scaffold leaves its
/// bottomNavigationBar where it is and lets the keyboard cover it, which is
/// how Save used to vanish when a field was tapped. Its own widget so only
/// this small subtree rebuilds on each frame of the keyboard's slide.
class _KeyboardLift extends StatelessWidget {
  final Widget child;

  const _KeyboardLift({required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: child,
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

/// The amount the user is typing: a big centred field that takes the pad's
/// keys (no system keyboard), with a live "= ₹165" under it when the text is
/// a sum. Still a plain [TextField], so a test or a hardware keyboard can
/// type into it too.
class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;
  final bool isExpense;
  final Currency currency;

  const _AmountField({
    required this.controller,
    required this.focusNode,
    required this.autofocus,
    required this.isExpense,
    required this.currency,
  });

  /// Shrinks the figures as a long sum grows, so more of it stays on screen.
  static double _fontSizeFor(int length) {
    if (length <= 8) return 44;
    if (length <= 11) return 36;
    if (length <= 15) return 30;
    return 24;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final heroStyle = tabularFigures(
            TextStyle(
              fontSize: _fontSizeFor(value.text.length),
              height: 48 / 44,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
              color: colors.ink,
            ),
          );
          return Column(
            children: [
              LayoutBuilder(
                builder: (context, constraints) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Text(
                        currency.symbol,
                        style: TextStyle(
                          fontSize: 20,
                          height: 26 / 20,
                          fontWeight: FontWeight.w700,
                          color: colors.ink3,
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (constraints.maxWidth - 48).clamp(
                          120.0,
                          double.infinity,
                        ),
                      ),
                      child: IntrinsicWidth(
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          autofocus: autofocus,
                          textAlign: TextAlign.center,
                          cursorColor: colors.ink2,
                          // The in-app pad is the keyboard. `none` keeps the
                          // system one down; the caret still blinks. Taps
                          // cannot park the caret mid-sum, because the pad
                          // always edits at the end.
                          keyboardType: TextInputType.none,
                          showCursor: true,
                          enableInteractiveSelection: false,
                          inputFormatters: [_amountExpressionFilter],
                          style: heroStyle,
                          // border/enabledBorder/focusedBorder all set to
                          // none: the app theme's focusedBorder is a lime
                          // outline (see AppTheme's inputDecorationTheme),
                          // which otherwise still shows through here since
                          // `border` alone only sets the fallback, not the
                          // focused/enabled states themselves. hintStyle
                          // matches the hero so the empty '0' is not the
                          // theme's small hint under a hero-height cursor.
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            hintText: '0',
                            hintStyle: heroStyle.copyWith(color: colors.ink3),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _AmountCaption(
                text: value.text,
                isExpense: isExpense,
                currency: currency,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// What the amount field accepts: digits, the decimal marks, and every
/// operator [evaluateAmountExpression] reads (a hardware keyboard types
/// ASCII `- * /`).
final _amountExpressionFilter = FilteringTextInputFormatter.allow(
  RegExp(r'[0-9.,+\-−–×÷*/]'),
);

/// The line under the amount: "Amount spent" until the text is a sum, then
/// its result ("= ₹165") or, when it cannot be one, why.
class _AmountCaption extends StatelessWidget {
  final String text;
  final bool isExpense;
  final Currency currency;

  const _AmountCaption({
    required this.text,
    required this.isExpense,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    var line = isExpense ? 'Amount spent' : 'Amount received';
    var style = AppType.caption.copyWith(color: colors.ink3);
    var live = false;

    if (isAmountExpression(text)) {
      final result = evaluateAmountExpression(text);
      final paise = result.paise;
      if (paise != null) {
        line = '= ${formatRupeesExact(paise, currency: currency)}';
        style = AppType.secondary.copyWith(
          color: colors.ink,
          fontWeight: FontWeight.w800,
        );
        live = true;
      } else if (result.error case final error?
          when error != AmountError.incomplete &&
              error != AmountError.invalid &&
              error != AmountError.empty) {
        line = amountErrorMessage(error);
        style = AppType.caption.copyWith(color: colors.crit);
        live = true;
      }
    }

    return Semantics(
      liveRegion: live,
      child: SizedBox(
        height: 20,
        child: Text(
          line,
          key: const ValueKey('add-amount-caption'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    );
  }
}

/// The category select field: a tappable closed row (tinted-circle icon +
/// name + chevron) that opens a floating [MenuAnchor] listing every category
/// for the current type - a native "form select" instead of the old
/// always-visible grid, freeing up space above the fold.
class _CategoryField extends StatelessWidget {
  final List<Category> categories;
  final Category? selected;
  final ValueChanged<int> onSelect;

  const _CategoryField({
    required this.categories,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    const panelPadding = 6.0;

    // A LayoutBuilder rather than a fixed width - the menu panel otherwise
    // sizes to its widest row instead of matching the field it hangs off.
    return LayoutBuilder(
      builder: (context, constraints) {
        return MenuAnchor(
          alignmentOffset: const Offset(0, 8),
          style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(colors.card),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            padding: const WidgetStatePropertyAll(EdgeInsets.all(panelPadding)),
          ),
          menuChildren: [
            for (final category in categories)
              SizedBox(
                width: constraints.maxWidth - panelPadding * 2,
                child: _CategoryMenuItem(
                  category: category,
                  selected: category.id == selected?.id,
                  colors: colors,
                  onSelect: () => onSelect(category.id),
                ),
              ),
          ],
          builder: (context, controller, _) {
            final isOpen = controller.isOpen;
            return PressableScale(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('add-category-field'),
                  onTap: () => isOpen ? controller.close() : controller.open(),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isOpen ? colors.brand : colors.line2,
                        width: isOpen ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        _CategoryIcon(category: selected, colors: colors),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            selected?.name ?? 'Select category',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: selected == null
                                  ? colors.ink3
                                  : colors.ink,
                            ),
                          ),
                        ),
                        AnimatedRotation(
                          turns: isOpen ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: Icon(
                            Icons.keyboard_arrow_down,
                            color: isOpen ? colors.brand : colors.ink3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// One row in the open category menu: tinted-circle icon + name, with a
/// checkmark and brand-soft highlight on whichever category is selected.
class _CategoryMenuItem extends StatelessWidget {
  final Category category;
  final bool selected;
  final StaxColors colors;
  final VoidCallback onSelect;

  const _CategoryMenuItem({
    required this.category,
    required this.selected,
    required this.colors,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return MenuItemButton(
      onPressed: onSelect,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(
          selected ? colors.brandSoft : Colors.transparent,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          _CategoryIcon(category: category, colors: colors),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? colors.brand : colors.ink,
              ),
            ),
          ),
          if (selected) Icon(Icons.check, size: 18, color: colors.brand),
        ],
      ),
    );
  }
}

/// The tinted-circle category glyph shared by the closed field and every
/// menu row - a neutral card2 circle when [category] is null (nothing
/// resolved yet, e.g. no categories exist for the current type).
class _CategoryIcon extends StatelessWidget {
  final Category? category;
  final StaxColors colors;

  const _CategoryIcon({required this.category, required this.colors});

  @override
  Widget build(BuildContext context) {
    final category = this.category;
    if (category == null) {
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: colors.card2, shape: BoxShape.circle),
        child: Icon(Icons.category_outlined, size: 18, color: colors.ink3),
      );
    }
    final visual = categoryVisual(category, colors);
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: tintOnCard(visual.color, colors.card),
        shape: BoxShape.circle,
      ),
      child: Icon(visual.icon, size: 18, color: visual.color),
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
  final FocusNode focusNode;
  final String hint;

  const _InlineField({
    required this.icon,
    required this.label,
    required this.controller,
    required this.focusNode,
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
              focusNode: focusNode,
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

/// Multi-select tag chips, plus a trailing "+ New tag" chip that opens the
/// same create sheet Settings > Tags uses - so a user isn't forced to leave
/// the Add flow just to create their first tag.
class _TagsField extends StatelessWidget {
  final List<Tag> allTags;
  final Set<int> selectedIds;
  final ValueChanged<int> onToggle;
  final VoidCallback onCreateNew;

  const _TagsField({
    required this.allTags,
    required this.selectedIds,
    required this.onToggle,
    required this.onCreateNew,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final tag in allTags)
          _TagChip(
            key: ValueKey('add-tag-chip-${tag.id}'),
            tag: tag,
            selected: selectedIds.contains(tag.id),
            onTap: () => onToggle(tag.id),
          ),
        GestureDetector(
          key: const ValueKey('add-tag-new-btn'),
          onTap: onCreateNew,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, size: 14, color: colors.ink2),
                const SizedBox(width: 4),
                Text(
                  'New tag',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.ink2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  final Tag tag;
  final bool selected;
  final VoidCallback onTap;

  const _TagChip({
    super.key,
    required this.tag,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tagColor = colorFromHex(tag.color) ?? colors.categories.other;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? tintOnCard(tagColor, colors.card) : colors.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? tagColor : colors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check, size: 13, color: tagColor),
              const SizedBox(width: 5),
            ],
            Text(
              tag.name,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? tagColor : colors.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bottom of the screen while the amount is being typed: the in-app pad
/// with its Save key, and "Save & add another" above it. It replaces
/// [_BottomActionBar] rather than stacking on it, so there is one Save at a
/// time and the pad never competes with the system keyboard for the space.
class _AmountPadPanel extends StatelessWidget {
  final String saveLabel;
  final bool saving;
  final bool saved;
  final bool showAddAnother;
  final ValueChanged<String> onKey;
  final VoidCallback onClear;
  final VoidCallback onSave;
  final VoidCallback onSaveAndAddAnother;

  const _AmountPadPanel({
    required this.saveLabel,
    required this.saving,
    required this.saved,
    required this.showAddAnother,
    required this.onKey,
    required this.onClear,
    required this.onSave,
    required this.onSaveAndAddAnother,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        // Large system text must not outgrow the keys.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showAddAnother) ...[
                _SaveAndAddAnotherButton(
                  saving: saving,
                  onTap: onSaveAndAddAnother,
                ),
                const SizedBox(height: 8),
              ],
              AmountPad(
                onKey: onKey,
                onClear: onClear,
                onSave: onSave,
                onSaveAndAddAnother: showAddAnother
                    ? onSaveAndAddAnother
                    : null,
                saving: saving,
                saved: saved,
                saveLabel: saveLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pinned action bar (button option D from design/transaction-patterns.html):
/// a full-width primary Save pill, with a full-width brand-soft tonal
/// "Save & add another" pill beneath it in create mode. Living in the
/// Scaffold's bottomNavigationBar slot rather than the ListView keeps Save
/// reachable in one tap no matter how long the form gets. Shown while a
/// payee or note is being typed (and while editing), lifted above the system
/// keyboard by [_KeyboardLift]; the amount has [_AmountPadPanel] instead.
class _BottomActionBar extends StatelessWidget {
  final String saveLabel;
  final bool saving;
  final bool saved;
  final bool showAddAnother;
  final VoidCallback onSave;
  final VoidCallback onSaveAndAddAnother;

  const _BottomActionBar({
    required this.saveLabel,
    required this.saving,
    required this.saved,
    required this.showAddAnother,
    required this.onSave,
    required this.onSaveAndAddAnother,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SaveButton(
              label: saveLabel,
              saving: saving,
              saved: saved,
              onTap: onSave,
            ),
            if (showAddAnother) ...[
              const SizedBox(height: 9),
              _SaveAndAddAnotherButton(
                saving: saving,
                onTap: onSaveAndAddAnother,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SaveButton extends StatelessWidget {
  final String label;
  final bool saving;
  final bool saved;
  final VoidCallback onTap;

  const _SaveButton({
    required this.label,
    required this.saving,
    required this.saved,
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
            onTap: saving || saved ? null : onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: AnimatedSwitcher(
                duration: Motion.fast,
                child: saved
                    ? Icon(
                        Icons.check_rounded,
                        key: const ValueKey('add-save-done'),
                        size: 24,
                        color: colors.brandOn,
                      )
                    : Row(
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
      ),
    );
  }
}

/// The tonal "Save & add another" pill - same shape and weight as
/// [_SaveButton], just in the brand-soft palette, so the pair in
/// [_BottomActionBar] reads as one decision with two real buttons instead
/// of a button plus an afterthought text link.
class _SaveAndAddAnotherButton extends StatelessWidget {
  final bool saving;
  final VoidCallback onTap;

  const _SaveAndAddAnotherButton({required this.saving, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: SizedBox(
        width: double.infinity,
        child: Material(
          color: colors.brandSoft,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('add-save-and-add-another-btn'),
            onTap: saving ? null : onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add, size: 17, color: colors.brand),
                  const SizedBox(width: 7),
                  Text(
                    'Save & add another',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: colors.brand,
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
