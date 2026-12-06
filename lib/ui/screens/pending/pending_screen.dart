import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../data/local/enums.dart';
import '../../../services/receipt_scan/parsed_receipt.dart';
import '../../../state/capture_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/formatters.dart';
import '../../widgets/empty_state.dart';
import '../add/add_screen.dart';
import '../../../utils/sms_capture_switch.dart';

Future<void> openPendingScreen(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const PendingScreen()));

/// "N to review" entry on Home and Activity, or "N added automatically"
/// while recent auto-adds can still be undone; hidden otherwise.
class PendingReviewCard extends ConsumerWidget {
  const PendingReviewCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Off in builds without SMS capture: rows from an earlier build stay in
    // the database, only the way in is hidden.
    if (!kSmsCapture || !ref.watch(smsCaptureFeatureProvider)) {
      return const SizedBox.shrink();
    }
    final count = ref.watch(pendingCountProvider).value ?? 0;
    final auto = ref.watch(recentAutoAddedProvider).value?.length ?? 0;
    if (count == 0 && auto == 0) return const SizedBox.shrink();
    final colors = context.colors;
    final label = count > 0 ? '$count to review' : '$auto added automatically';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: '$label, captured from bank SMS',
        excludeSemantics: true,
        child: Material(
          color: colors.brandSoft,
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: InkWell(
            key: const ValueKey('pending-review-card-btn'),
            borderRadius: BorderRadius.circular(AppRadius.control),
            onTap: () {
              Haptics.light();
              openPendingScreen(context);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.sms_outlined, size: 20, color: colors.ink),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: AppType.secondary.copyWith(
                          color: colors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 20, color: colors.ink2),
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

/// The Pending inbox: SMS captures waiting for Add, Edit or Dismiss.
class PendingScreen extends ConsumerWidget {
  const PendingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final captures = ref.watch(pendingCapturesProvider).value;
    final auto = ref.watch(recentAutoAddedProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('To review')),
      body: SafeArea(
        child: captures == null
            ? const Center(child: CircularProgressIndicator())
            : captures.isEmpty && auto.isEmpty
            ? const Center(
                child: EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'Nothing to review',
                  subtitle: 'New bank SMS land here first',
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  for (final c in captures) ...[
                    _CaptureCard(key: ValueKey('pending-${c.id}'), capture: c),
                    const SizedBox(height: 12),
                  ],
                  if (auto.isNotEmpty) _AutoAddedSection(auto),
                ],
              ),
      ),
    );
  }
}

/// Last week's auto-adds, each with Undo (back to the inbox, auto-add off).
class _AutoAddedSection extends ConsumerWidget {
  const _AutoAddedSection(this.captures);
  final List<PendingCapture> captures;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(
            'Added automatically',
            style: AppType.section.copyWith(color: colors.ink2),
          ),
        ),
        for (final c in captures)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(
              c.merchantRaw ?? 'Unknown merchant',
              style: AppType.body.copyWith(color: colors.ink),
            ),
            subtitle: Text(
              [
                formatSignedRupees(
                  c.amountPaise,
                  isIncome: c.type == TransactionType.income,
                  currency: currency,
                ),
                formatRelativeTime(c.occurredAt),
              ].join(' \u00B7 '),
              style: AppType.caption.copyWith(color: colors.ink2),
            ),
            trailing: TextButton(
              key: ValueKey('pending-${c.id}-undo-btn'),
              onPressed: () {
                Haptics.selection();
                ref
                    .read(captureServiceProvider)
                    .undoAutoAdd(c.id)
                    .catchError(
                      (Object e) => debugPrint('_AutoAddedSection.undo: $e'),
                    );
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.ink,
              ),
              child: const Text('Undo'),
            ),
          ),
      ],
    );
  }
}

class _CaptureCard extends ConsumerStatefulWidget {
  const _CaptureCard({super.key, required this.capture});
  final PendingCapture capture;

  @override
  ConsumerState<_CaptureCard> createState() => _CaptureCardState();
}

class _CaptureCardState extends ConsumerState<_CaptureCard> {
  late final Future<int?> _suggested = ref
      .read(captureServiceProvider)
      .suggestCategoryId(widget.capture);
  bool _trust = false;
  bool _busy = false;

  PendingCapture get _c => widget.capture;
  bool get _isCredit => _c.type == TransactionType.income;
  bool get _skipSuggested => _c.status == CaptureStatus.skipSuggested;

  // No permanent trust offered on a card Stax itself flagged.
  bool get _flagged => _c.heldReason != null || _c.possibleDuplicateOf != null;

  Category? _category(List<Category> all, int? suggestedId) {
    for (final c in all) {
      if (c.id == suggestedId) return c;
    }
    final fallback = _isCredit ? 'Income' : 'Other';
    for (final c in all) {
      if (c.name == fallback) return c;
    }
    return all.isEmpty ? null : all.first;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(Category category) => _run(() async {
    final service = ref.read(captureServiceProvider);
    final accountId = await _askAccount();
    await service.confirm(
      _c.id,
      categoryId: category.id,
      accountId: accountId,
      trustMerchant: _trust,
    );
    Haptics.success();
  });

  /// Asks once which account a new last-4 belongs to (only with 2+ accounts).
  Future<int?> _askAccount() async {
    final last4 = _c.accountLast4;
    if (last4 == null) return null;
    final service = ref.read(captureServiceProvider);
    if (await service.linkedAccountId(last4) != null) return null;
    final accounts = ref.read(accountsProvider).value ?? const <Account>[];
    if (accounts.length < 2 || !mounted) return null;
    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Which account ends in $last4?',
                  style: AppType.headline.copyWith(
                    color: sheetContext.colors.ink,
                  ),
                ),
              ),
              for (final a in accounts)
                ListTile(
                  title: Text(a.name),
                  onTap: () => Navigator.of(sheetContext).pop(a.id),
                ),
              ListTile(
                title: const Text('Not now'),
                onTap: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _edit(Category? category) => _run(() async {
    final last4 = _c.accountLast4;
    final accountId = last4 == null
        ? null
        : await ref.read(captureServiceProvider).linkedAccountId(last4);
    if (!mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AddScreen(
          prefill: ParsedReceipt(
            amountPaise: _c.amountPaise,
            currencyCode: 'INR',
            occurredAt: _c.occurredAt,
            payee: _c.merchantRaw,
            type: _c.type,
            source: TransactionSource.sms,
          ),
          captureId: _c.id,
          trustMerchant: _trust,
          prefillCategoryId: category?.id,
          prefillAccountId: accountId,
        ),
      ),
    );
  });

  Future<void> _dismiss() => _run(() async {
    Haptics.selection();
    await ref.read(captureServiceProvider).dismiss(_c.id);
  });

  Future<void> _notTransaction() => _run(() async {
    Haptics.selection();
    await ref.read(captureServiceProvider).markNotTransaction(_c.id);
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final currency = ref.watch(activeCurrencyProvider);
    final categories = ref.watch(categoriesProvider).value ?? const [];
    // Kept loaded so Add can ask which account a new last-4 belongs to.
    ref.watch(accountsProvider);
    final merchant = _c.merchantRaw ?? 'Unknown merchant';
    final amount = formatSignedRupees(
      _c.amountPaise,
      isIncome: _isCredit,
      currency: currency,
    );
    final typeWord = _isCredit ? 'Credit' : 'Debit';
    final amountColor = _isCredit ? colors.goodInk : colors.ink;
    final meta = [
      if (_c.accountLast4 != null) 'Account ...${_c.accountLast4}',
      formatRelativeTime(_c.occurredAt),
    ].join(' · ');

    return FutureBuilder<int?>(
      future: _suggested,
      builder: (context, snap) {
        final category = _category(categories, snap.data);
        return Material(
          color: colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: BorderSide(color: colors.line2),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label:
                      '$typeWord ${formatRupees(_c.amountPaise, currency: currency)}, '
                      '$merchant, $meta',
                  excludeSemantics: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _isCredit
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                        size: 20,
                        color: amountColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              merchant,
                              style: AppType.headline.copyWith(
                                color: colors.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              meta,
                              style: AppType.caption.copyWith(
                                color: colors.ink3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            amount,
                            style: AppType.headline.copyWith(
                              color: amountColor,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            typeWord,
                            style: AppType.caption.copyWith(color: amountColor),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (category != null)
                      _Chip(icon: Icons.sell_outlined, label: category.name),
                    if (_c.possibleDuplicateOf != null)
                      const _Chip(
                        icon: Icons.content_copy_rounded,
                        label: 'Possible duplicate',
                        warn: true,
                      ),
                    if (_c.heldReason case final reason?)
                      _Chip(
                        icon: Icons.shield_outlined,
                        label: reason,
                        warn: true,
                      ),
                  ],
                ),
                if (_skipSuggested) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        size: 18,
                        color: colors.warn,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Looks like a card bill or transfer: skip?',
                          style: AppType.secondary.copyWith(color: colors.ink2),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_flagged && !_skipSuggested) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Check this one before adding',
                    key: ValueKey('pending-${_c.id}-check-caption'),
                    style: AppType.secondary.copyWith(color: colors.ink2),
                  ),
                ] else if (_c.merchantKey != null && !_skipSuggested)
                  SwitchListTile(
                    key: ValueKey('pending-${_c.id}-auto-add-switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Auto-add from now on',
                      style: AppType.secondary.copyWith(color: colors.ink),
                    ),
                    value: _trust,
                    onChanged: (v) {
                      Haptics.selection();
                      setState(() => _trust = v);
                    },
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _skipSuggested
                          ? FilledButton(
                              key: ValueKey('pending-${_c.id}-skip-btn'),
                              onPressed: _busy ? null : _dismiss,
                              style: _primaryStyle(colors),
                              child: const Text('Skip'),
                            )
                          : FilledButton(
                              key: ValueKey('pending-${_c.id}-add-btn'),
                              onPressed: _busy || category == null
                                  ? null
                                  : () => _add(category),
                              style: _primaryStyle(colors),
                              child: const Text('Add'),
                            ),
                    ),
                    if (_skipSuggested) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        key: ValueKey('pending-${_c.id}-add-btn'),
                        onPressed: _busy || category == null
                            ? null
                            : () => _add(category),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(64, 48),
                          foregroundColor: colors.ink,
                        ),
                        child: const Text('Add anyway'),
                      ),
                    ],
                    PopupMenuButton<String>(
                      key: ValueKey('pending-${_c.id}-more-btn'),
                      tooltip: 'More actions',
                      icon: Icon(Icons.more_horiz_rounded, color: colors.ink2),
                      onSelected: (v) => switch (v) {
                        'edit' => _edit(category),
                        'not' => _notTransaction(),
                        _ => _dismiss(),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(
                          value: 'not',
                          child: Text('Not a transaction'),
                        ),
                        PopupMenuItem(value: 'dismiss', child: Text('Dismiss')),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  ButtonStyle _primaryStyle(StaxColors colors) => FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(48),
    backgroundColor: colors.brand,
    foregroundColor: colors.brandOn,
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, this.warn = false});
  final IconData icon;
  final String label;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = warn ? colors.warn : colors.ink2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: warn ? colors.warnSoft : colors.card2,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Text(label, style: AppType.caption.copyWith(color: fg)),
        ],
      ),
    );
  }
}
