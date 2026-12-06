import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';
import 'package:stax/services/receipt_scan/parsed_receipt.dart';
import 'package:stax/services/receipt_scan/receipt_parser.dart';
import 'package:stax/services/receipt_scan/receipt_store.dart';
import 'package:stax/utils/amount_expression.dart';
import 'package:stax/utils/money_parse.dart';

import '../../../state/add_suggestion_providers.dart';
import '../../../state/backup_providers.dart';
import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../../utils/clock.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/amount_text.dart';
import '../../utils/currency.dart';
import '../../utils/exact_money.dart';
import '../../utils/formatters.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/pressable_scale.dart';
import '../settings/tags_screen.dart';
import 'amount_pad.dart';
import 'category_chip_row.dart';
import 'date_time_chips.dart';
import 'payee_suggestion_strip.dart';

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

  /// The digit grouping the amount text currently wears (see
  /// [groupAmountText]); regrouped when the currency's changes.
  late CurrencyGrouping _grouping;

  TransactionType _type = TransactionType.expense;
  int? _selectedCategoryId;
  int? _selectedAccountId;
  DateTime _occurredAt = appNow();
  // The "Count toward budget" switch, off: this expense stays out of the
  // budget figures. Only meaningful for expenses.
  bool _excludeFromBudget = false;
  bool _saving = false;
  // Plain flag, set before the confirm dialog's await: two taps in one frame
  // would otherwise open two dialogs, and a double confirm pops twice.
  bool _confirmingDelete = false;
  bool _saved = false;
  bool _accountTouched = false;

  /// Whether the category / account on screen is the user's own say for this
  /// entry (a pick, a prefill or the entry being edited) rather than a
  /// default, a receipt guess, something carried over from the entry before
  /// or a payee suggestion's. Payee suggestions only fill what is not.
  bool _categoryExplicit = false;
  bool _accountExplicit = false;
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
    _grouping = ref.read(activeCurrencyProvider).grouping;
    _amountFocus.addListener(_onAmountFocusChange);
    _payeeFocus.addListener(_onTextFieldFocusChange);
    _noteFocus.addListener(_onTextFieldFocusChange);
    final editing = widget.editing;
    if (editing != null) {
      _setAmountText(formatPaiseAsInput(editing.amountPaise));
      _payeeController.text = editing.payee ?? '';
      _noteController.text = editing.note ?? '';
      _type = editing.type;
      _excludeFromBudget = editing.excludeFromBudget;
      _selectedCategoryId = editing.categoryId;
      _selectedAccountId = editing.accountId;
      _categoryExplicit = true;
      _accountExplicit = true;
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
    _categoryExplicit = widget.prefillCategoryId != null;
    if (widget.prefillAccountId case final accountId?) {
      _selectedAccountId = accountId;
      _accountTouched = true;
      _accountExplicit = true;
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
      _setAmountText(formatPaiseAsInput(draft.amountPaise!));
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

  /// Resolves the effective category, strongest first: an explicit user pick
  /// (or a prefilled one), then the scan/share guess if it matches a real
  /// category for [_type], then the category the newest entry of this kind
  /// used, and only with no history the first one in the list.
  int? _resolvedCategoryId(List<Category> categories) {
    final selected = _selectedCategoryId;
    if (selected != null) return selected;
    final forType = _categoriesForType(categories);
    final guessed = resolveCategoryId(_categoryGuess, forType);
    if (guessed != null) return guessed;
    final lastUsed = ref.read(lastUsedCategoryIdsProvider).value?[_type];
    if (lastUsed != null && forType.any((c) => c.id == lastUsed)) {
      return lastUsed;
    }
    return _firstValidCategory(categories);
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

  /// Writes [plain] (no grouping marks) to the amount field, grouped, with
  /// the caret at the end where the pad always edits.
  void _setAmountText(String plain) {
    final text = groupAmountText(plain, _grouping);
    _amountController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// The amount as the pad and the evaluator read it: no grouping marks.
  String get _plainAmount => ungroupAmountText(_amountController.text);

  /// The currency's grouping changed (settings finished loading, or it was
  /// switched): regroup what is on screen.
  void _regroupAmount(CurrencyGrouping grouping) {
    if (grouping == _grouping) return;
    final plain = _plainAmount;
    _grouping = grouping;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _setAmountText(plain);
    });
  }

  void _onPadKey(String key) {
    if (key == amountEqualsKey) {
      final settled = settleAmountText(_plainAmount);
      if (settled == null) {
        Haptics.warning();
        return;
      }
      _setAmountText(settled);
      return;
    }
    _setAmountText(applyAmountKey(_plainAmount, key));
  }

  /// A suggested payee was tapped: write it, then fill the category and
  /// account from that payee's newest entry, but only the ones the user has
  /// not chosen for this entry, and only if they still exist and fit.
  void _pickPayee(PayeeUse use) {
    final text = use.payee;
    _payeeController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    final categories = ref.read(categoriesProvider).value ?? const [];
    final accounts = ref.read(accountsProvider).value ?? const [];
    setState(() {
      final fits = _categoriesForType(
        categories,
      ).any((c) => c.id == use.categoryId && !c.archived);
      if (!_categoryExplicit && fits) _selectedCategoryId = use.categoryId;

      final accountId = use.accountId;
      final exists =
          accountId != null &&
          accounts.any((a) => a.id == accountId && !a.archived);
      if (!_accountExplicit && exists) _selectedAccountId = accountId;
    });
  }

  /// Today or Yesterday: that calendar day, at the time of day it is now.
  /// A chip that is already selected leaves the entry as it is, so a time set
  /// by hand is not thrown away by tapping the day it is already on.
  void _setDay(DateTime day) {
    if (isSameCalendarDay(_occurredAt, day)) return;
    final now = appNow();
    setState(() {
      _occurredAt = DateTime(
        day.year,
        day.month,
        day.day,
        now.hour,
        now.minute,
      );
    });
  }

  /// Opens the date picker only; the time of day stays as it is.
  Future<void> _pickDate() async {
    final first = DateTime(2020);
    final last = appNow().add(const Duration(days: 1));
    final initial = _occurredAt.isBefore(first)
        ? first
        : _occurredAt.isAfter(last)
        ? last
        : _occurredAt;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (date == null || !mounted) return;
    setState(() {
      _occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        _occurredAt.hour,
        _occurredAt.minute,
      );
    });
  }

  /// Opens the time picker only; the date stays as it is.
  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (time == null || !mounted) return;
    setState(() {
      _occurredAt = DateTime(
        _occurredAt.year,
        _occurredAt.month,
        _occurredAt.day,
        time.hour,
        time.minute,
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
                onTap: () {
                  Haptics.selection();
                  Navigator.of(sheetContext).pop();
                },
              ),
              for (final account in accounts)
                ListTile(
                  title: Text(account.name),
                  trailing: _selectedAccountId == account.id
                      ? Icon(Icons.check, color: colors.brand)
                      : null,
                  onTap: () {
                    Haptics.selection();
                    Navigator.of(sheetContext).pop(account.id);
                  },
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
      _accountExplicit = true;
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// What gets saved for the switch: only an expense can sit outside the
  /// budget.
  bool get _keepsOutOfBudget =>
      _type == TransactionType.expense && _excludeFromBudget;

  Future<void> _save({required bool addAnother}) async {
    // Re-entrancy guard. The Save button is disabled via `saving`, but
    // setState doesn't rebuild synchronously, so two taps landing in the
    // same frame both saw the old value and both wrote.
    if (_saving) return;

    // A sum left unevaluated ("120+45") is worked out here, so Save never
    // needs an "=" first.
    final amount = evaluateAmountExpression(_plainAmount);
    final amountPaise = amount.paise;
    if (amountPaise == null) {
      Haptics.warning();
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

    // The default category is read once when Add opens; a very quick Save
    // must not slip past it and land on the first category in the list.
    if (_selectedCategoryId == null) {
      try {
        await ref.read(lastUsedCategoryIdsProvider.future);
      } catch (_) {
        // No history to learn from; the fallback below still applies.
      }
      if (!mounted) return;
    }
    final categories = ref.read(categoriesProvider).value ?? const [];
    final categoryId = _resolvedCategoryId(categories);
    if (categoryId == null) {
      Haptics.warning();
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
            excludeFromBudget: Value(_keepsOutOfBudget),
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
        // The shared image is copied into the app here, on save, and not
        // before: backing out of the screen leaves no file behind.
        final draftReceipt = _receiptPath;
        ReceiptStore? receipts;
        String? keptReceipt;
        if (draftReceipt != null) {
          try {
            receipts = await ref.read(receiptStoreProvider)();
          } catch (e) {
            debugPrint('AddScreen._save: no receipt store (${e.runtimeType})');
          }
          keptReceipt = await keepReceipt(receipts, draftReceipt);
        }
        try {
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
              receiptPath: Value(keptReceipt),
              excludeFromBudget: Value(_keepsOutOfBudget),
            ),
            tagIds,
          );
        } catch (_) {
          // The entry was not saved, so its image must not stay either.
          if (keptReceipt != null && keptReceipt != draftReceipt) {
            await receipts?.delete(keptReceipt);
          }
          rethrow;
        }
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
    // Saved while browsing another month: follow the entry, so Home and
    // Budgets show where it landed instead of looking like nothing happened.
    ref.read(selectedMonthProvider.notifier).select((
      year: _occurredAt.year,
      month: _occurredAt.month,
    ));

    if (addAnother) {
      _amountController.clear();
      _payeeController.clear();
      _noteController.clear();
      setState(() {
        _occurredAt = appNow();
        // Don't let a scan/share-originated entry's source/receipt leak
        // into the next, unrelated entry typed right after it.
        _source = TransactionSource.manual;
        _receiptPath = null;
        _categoryGuess = null;
        _selectedTagIds = {};
        // A one-off must not leak onto the next entry.
        _excludeFromBudget = false;
        _amountMode = true;
        // The next entry starts on the category just used, whether it was
        // picked, guessed from a receipt or the default.
        _selectedCategoryId = categoryId;
        _categoryExplicit = false;
        _accountExplicit = false;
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
      final db = ref.read(databaseProvider);
      final openReceipts = ref.read(receiptStoreProvider);
      await ref
          .read(transactionRepositoryProvider)
          .deleteTransaction(editing.id);
      // The entry is gone for good (no Undo from here): so is its image.
      if (editing.receiptPath != null) {
        try {
          await deleteReceiptIfUnused(
            await openReceipts(),
            db,
            editing.receiptPath,
          );
        } catch (e) {
          debugPrint('AddScreen._delete: receipt kept (${e.runtimeType})');
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.medium();
    Navigator.of(context).pop();
  }

  /// Categories usable for [_type]: kind-agnostic ("both") categories plus
  /// ones matching the current Spend/Income toggle exactly. Backs both the
  /// category row and menu (so an off-kind category can't be selected) and
  /// [_firstValidCategory]'s fallback pick.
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
    if (matching.isEmpty) return null;
    return matching
        .firstWhere((c) => !c.archived, orElse: () => matching.first)
        .id;
  }

  String? _nullIfBlank(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// The close icon leaves at once (not while a save is running), with or
  /// without the pad up; only the system Back is held back for the pad.
  void _close() {
    if (_saving) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // The pad stands in for the keyboard, so the first Back puts it away, as
    // it would a system keyboard, and the next one leaves.
    canPop: !_saving && !_amountMode,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop || _saving || !_amountMode) return;
      _amountFocus.unfocus();
      setState(() => _amountMode = false);
    },
    child: _buildScaffold(context),
  );

  Widget _buildScaffold(BuildContext context) {
    final colors = context.colors;
    final categoriesAsync = ref.watch(categoriesProvider);
    final accountsAsync = ref.watch(accountsProvider);
    final tagsAsync = ref.watch(tagsProvider);
    final currency = ref.watch(activeCurrencyProvider);
    final calculatorPad = ref.watch(calculatorPadProvider);
    _regroupAmount(currency.grouping);
    final isExpense = _type == TransactionType.expense;
    final lastUsedAsync = ref.watch(lastUsedCategoryIdsProvider);
    // Read ahead so the payee suggestions are there the moment the field is.
    ref.watch(payeeHistoryProvider(_type));
    final awaitingDefault =
        !_isEditing &&
        _selectedCategoryId == null &&
        _categoryGuess == null &&
        lastUsedAsync.isLoading;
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
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _close),
        title: Text(
          _isEditing ? 'Edit' : (isExpense ? 'New expense' : 'New income'),
        ),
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
              onChanged: (t) {
                if (t == _type) return;
                Haptics.selection();
                setState(() {
                  _type = t;
                  _excludeFromBudget = false;
                  // The previous selection may not exist in the new kind's
                  // grid at all (see _categoriesForType below) - reset it
                  // rather than silently saving to a hidden, off-kind category.
                  _selectedCategoryId = null;
                  _categoryExplicit = false;
                });
              },
            ),
            const SizedBox(height: 14),
            _AmountField(
              controller: _amountController,
              focusNode: _amountFocus,
              autofocus: !_isEditing,
              isExpense: isExpense,
              currency: currency,
              calculator: calculatorPad,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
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
                // Wait for the default (a fraction of a second) rather than
                // showing the first category and then switching it.
                if (awaitingDefault) {
                  return const SizedBox(
                    height: 48,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final categoriesForType = _categoriesForType(categories);
                final resolvedId = _resolvedCategoryId(categories);
                final matches = categoriesForType.where(
                  (c) => c.id == resolvedId,
                );
                return CategoryChipRow(
                  type: _type,
                  categories: categoriesForType,
                  selected: matches.isEmpty ? null : matches.first,
                  offerFrequent: !_isEditing,
                  onSelect: (id) => setState(() {
                    _selectedCategoryId = id;
                    _categoryExplicit = true;
                  }),
                );
              },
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
                  // First, so it stays in reach above the pad and the payee
                  // suggestions fill the category and account in view below.
                  _InlineField(
                    icon: Icons.storefront_outlined,
                    label: isExpense ? 'Paid to' : 'Received from',
                    controller: _payeeController,
                    focusNode: _payeeFocus,
                    fieldKey: const ValueKey('add-payee-field'),
                    hint: isExpense
                        ? 'Paid to (name or place)'
                        : 'Received from (name or place)',
                    capitalization: TextCapitalization.words,
                  ),
                  Divider(height: 1, color: colors.line2),
                  _DateRow(
                    value: _occurredAt,
                    onToday: () => _setDay(appNow()),
                    onYesterday: () => _setDay(dayBefore(appNow())),
                    onPickDate: _pickDate,
                    onPickTime: _pickTime,
                  ),
                  Divider(height: 1, color: colors.line2),
                  accountsAsync.when(
                    loading: () => const _SettingsRowSkeleton(),
                    error: (err, st) => const SizedBox.shrink(),
                    data: (accounts) {
                      final chosen = _selectedAccountId != null;
                      final selectedName = !chosen
                          ? (_accountTouched ? 'None' : 'Add an account')
                          : accounts
                                .firstWhere((a) => a.id == _selectedAccountId)
                                .name;
                      return _SettingsRow(
                        key: const ValueKey('add-account-row'),
                        icon: Icons.account_balance_wallet_outlined,
                        label: 'Account',
                        value: selectedName,
                        isPlaceholder: !chosen && !_accountTouched,
                        onTap: () => _pickAccount(accounts),
                      );
                    },
                  ),
                  Divider(height: 1, color: colors.line2),
                  _InlineField(
                    icon: Icons.notes_outlined,
                    label: 'Note',
                    controller: _noteController,
                    focusNode: _noteFocus,
                    fieldKey: const ValueKey('add-note-field'),
                    hint: 'Add a note',
                    multiline: true,
                    capitalization: TextCapitalization.sentences,
                  ),
                  // Not for a captured SMS: that path saves through the
                  // capture service. Edit the entry after if it needs it.
                  if (isExpense && widget.captureId == null) ...[
                    Divider(height: 1, color: colors.line2),
                    _BudgetSwitchRow(
                      key: const ValueKey('add-count-toward-budget'),
                      counts: !_excludeFromBudget,
                      onChanged: (counts) {
                        Haptics.selection();
                        setState(() => _excludeFromBudget = !counts);
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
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
                onToggle: (id) {
                  Haptics.selection();
                  setState(() {
                    final updated = {..._selectedTagIds};
                    if (!updated.remove(id)) updated.add(id);
                    _selectedTagIds = updated;
                  });
                },
                onCreateNew: () {
                  Haptics.light();
                  _createTagInline();
                },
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
                  calculator: calculatorPad,
                  onKey: _onPadKey,
                  onClear: () => _setAmountText(''),
                  onSave: () => _save(addAnother: false),
                  onSaveAndAddAnother: () => _save(addAnother: true),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Only while the payee itself is being typed in.
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        _payeeFocus,
                        _payeeController,
                      ]),
                      builder: (context, _) => _payeeFocus.hasFocus
                          ? PayeeSuggestionStrip(
                              type: _type,
                              typed: _payeeController.text,
                              onPick: _pickPayee,
                            )
                          : const SizedBox.shrink(),
                    ),
                    _BottomActionBar(
                      saveLabel: _isEditing
                          ? 'Save changes'
                          : (isExpense ? 'Save expense' : 'Save income'),
                      saving: _saving,
                      saved: _saved,
                      showAddAnother: showAddAnother,
                      onSave: () => _save(addAnother: false),
                      onSaveAndAddAnother: () => _save(addAnother: true),
                    ),
                  ],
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
    // The fill says which is chosen; a tick here would read as the same
    // glyph as Save's.
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? colors.brand : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: selected ? colors.brandOn : colors.ink2,
            ),
          ),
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

  /// Whether sums are allowed. Off, the field takes one plain number, from
  /// the pad or a hardware keyboard.
  final bool calculator;

  const _AmountField({
    required this.controller,
    required this.focusNode,
    required this.autofocus,
    required this.isExpense,
    required this.currency,
    required this.calculator,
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
              fontSize: _fontSizeFor(ungroupAmountText(value.text).length),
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
                          key: const ValueKey('add-amount-field'),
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
                          inputFormatters: [
                            calculator
                                ? _amountExpressionFilter
                                : _plainAmountFilter,
                            AmountGroupingFormatter(currency.grouping),
                          ],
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

/// The basic numpad's field: one plain number, no operators.
final _plainAmountFilter = FilteringTextInputFormatter.allow(
  amountInputPattern,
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

    final plain = ungroupAmountText(text);
    if (isAmountExpression(plain)) {
      final result = evaluateAmountExpression(plain);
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

/// The card's first row: the calendar glyph the other rows have, then the
/// date and time chips.
class _DateRow extends StatelessWidget {
  final DateTime value;
  final VoidCallback onToday;
  final VoidCallback onYesterday;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;

  const _DateRow({
    required this.value,
    required this.onToday,
    required this.onYesterday,
    required this.onPickDate,
    required this.onPickTime,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 9),
            child: _RowIconTile(icon: Icons.calendar_today_outlined),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DateTimeChips(
              value: value,
              now: appNow(),
              onToday: onToday,
              onYesterday: onYesterday,
              onPickDate: onPickDate,
              onPickTime: onPickTime,
            ),
          ),
        ],
      ),
    );
  }
}

/// A card row that opens a picker: icon tile, the current value (left-aligned
/// like the typed rows) and a chevron. [label] is what a screen reader names
/// it; the value alone is what shows.
class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  /// The value is a prompt ("Add an account"), not a choice yet.
  final bool isPlaceholder;
  final VoidCallback onTap;

  const _SettingsRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.isPlaceholder = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: '$label, $value',
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                _RowIconTile(icon: icon),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: isPlaceholder
                        ? TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.ink3,
                          )
                        : TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colors.ink,
                          ),
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: colors.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Count toward budget": on by default. Off keeps a one-off (a reimbursed
/// bill, a trip) out of the budget figures; it still shows in Spent, Activity
/// and Insights.
class _BudgetSwitchRow extends StatelessWidget {
  final bool counts;
  final ValueChanged<bool> onChanged;

  const _BudgetSwitchRow({
    super.key,
    required this.counts,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      toggled: counts,
      label: counts
          ? 'Count toward budget, on'
          : 'Count toward budget, off, kept out of budget figures',
      onTap: () => onChanged(!counts),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onChanged(!counts),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              const _RowIconTile(icon: Icons.pie_chart_outline_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Count toward budget',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    if (!counts)
                      Text(
                        'Kept out of budget figures',
                        style: AppType.caption.copyWith(color: colors.ink3),
                      ),
                  ],
                ),
              ),
              Switch(value: counts, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// The 30dp tinted square every card row starts with.
class _RowIconTile extends StatelessWidget {
  final IconData icon;

  const _RowIconTile({required this.icon});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 16, color: colors.ink2),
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

/// A card row you type into: icon tile, then the field, left-aligned like
/// every other row. [label] names it for a screen reader (the hint is only
/// there while it is empty).
class _InlineField extends StatelessWidget {
  final IconData icon;
  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final Key fieldKey;

  /// Several lines (up to three) and Enter makes a new one.
  final bool multiline;
  final TextCapitalization capitalization;

  const _InlineField({
    required this.icon,
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.fieldKey,
    this.multiline = false,
    this.capitalization = TextCapitalization.none,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          _RowIconTile(icon: icon),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              label: label,
              child: TextField(
                key: fieldKey,
                controller: controller,
                focusNode: focusNode,
                cursorColor: colors.ink2,
                textCapitalization: capitalization,
                keyboardType: multiline ? TextInputType.multiline : null,
                minLines: 1,
                maxLines: multiline ? 3 : 1,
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
                  // No inset, so the text starts where the Account row's does.
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: hint,
                  hintStyle: TextStyle(fontSize: 13, color: colors.ink3),
                ),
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
  final bool calculator;
  final ValueChanged<String> onKey;
  final VoidCallback onClear;
  final VoidCallback onSave;
  final VoidCallback onSaveAndAddAnother;

  const _AmountPadPanel({
    required this.saveLabel,
    required this.saving,
    required this.saved,
    required this.showAddAnother,
    required this.calculator,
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
        // Room under the keys for the gesture handle.
        minimum: const EdgeInsets.fromLTRB(12, 10, 12, 16),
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
                  compact: true,
                ),
                const SizedBox(height: 4),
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
                calculator: calculator,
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
///
/// [compact] is the pad's version: no fill, so the pad's tall Save key is the
/// one filled action on screen and this reads as the quieter choice.
class _SaveAndAddAnotherButton extends StatelessWidget {
  final bool saving;
  final VoidCallback onTap;
  final bool compact;

  const _SaveAndAddAnotherButton({
    required this.saving,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: SizedBox(
        width: double.infinity,
        child: Material(
          color: compact ? Colors.transparent : colors.brandSoft,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('add-save-and-add-another-btn'),
            onTap: saving ? null : onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: compact ? 11 : 13),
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
