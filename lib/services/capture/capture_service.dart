import 'dart:math' show max;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../data/local/app_database.dart';
import '../../data/local/enums.dart';
import '../receipt_scan/receipt_parser.dart';
import 'sms_parser.dart';

/// What one [CaptureService.ingest] call did with its messages.
class IngestResult {
  /// New rows in the Pending inbox (skip-suggested transfers included).
  final int pending;

  /// Transactions created directly for trusted merchants.
  final int autoAdded;

  /// Not a transaction, or from an ignored merchant.
  final int skipped;

  /// Already captured before (same fingerprint).
  final int duplicates;

  const IngestResult({
    this.pending = 0,
    this.autoAdded = 0,
    this.skipped = 0,
    this.duplicates = 0,
  });
}

const _inbox = [CaptureStatus.pending, CaptureStatus.skipSuggested];

enum _Outcome { pending, autoAdded, skipped, duplicate }

/// Turns queued SMS into Pending captures or trusted auto-adds, and backs
/// the inbox actions. Only parsed fields are stored, never the raw text.
class CaptureService {
  CaptureService(this._db);

  final AppDatabase _db;

  /// Parses [messages] in one transaction, so a failure stores nothing and
  /// the caller can retry. Does nothing while SMS capture is disabled.
  Future<IngestResult> ingest(List<RawSms> messages) async {
    final settings = await _db.settingsRepository.getSettings();
    if (!settings.smsCaptureEnabled) return const IngestResult();
    return _db.transaction(() => _ingest(messages));
  }

  /// "Import last 90 days": like [ingest] but never auto-adds, so every
  /// old alert lands in Pending. Stamps `smsHistoryImportedAt` in the same
  /// transaction.
  Future<IngestResult> importHistory(List<RawSms> messages) async {
    final settings = await _db.settingsRepository.getSettings();
    if (!settings.smsCaptureEnabled) return const IngestResult();
    return _db.transaction(() async {
      final result = await _ingest(messages, autoAdd: false);
      await _db.settingsRepository.updateSettings(
        SettingsCompanion(smsHistoryImportedAt: Value(DateTime.now())),
      );
      return result;
    });
  }

  /// Each message runs in its own savepoint: one that throws is counted as
  /// skipped and never aborts the batch.
  Future<IngestResult> _ingest(
    List<RawSms> messages, {
    bool autoAdd = true,
  }) async {
    final counts = {for (final o in _Outcome.values) o: 0};
    for (final sms in messages) {
      _Outcome outcome;
      try {
        outcome = await _db.transaction(() => _ingestOne(sms, autoAdd));
      } catch (e) {
        debugPrint('CaptureService._ingest: skipped (${e.runtimeType})');
        outcome = _Outcome.skipped;
      }
      counts[outcome] = counts[outcome]! + 1;
    }
    return IngestResult(
      pending: counts[_Outcome.pending]!,
      autoAdded: counts[_Outcome.autoAdded]!,
      skipped: counts[_Outcome.skipped]!,
      duplicates: counts[_Outcome.duplicate]!,
    );
  }

  Future<_Outcome> _ingestOne(RawSms sms, bool autoAdd) async {
    final parsed = parseSms(sms);
    final rule = await _rule(parsed?.merchantKey);
    if (parsed == null || rule?.kind == MerchantRuleKind.ignore) {
      return _Outcome.skipped;
    }
    final fingerprint = parsed.fingerprint;
    final seen = await (_db.select(
      _db.pendingCaptures,
    )..where((p) => p.fingerprint.equals(fingerprint))).getSingleOrNull();
    if (seen != null) return _Outcome.duplicate;
    final duplicateOf = await _possibleDuplicate(parsed);
    final twin = await _hasInboxTwin(parsed);
    // Parsed fields only: the raw SMS text is never stored.
    final row = PendingCapturesCompanion.insert(
      fingerprint: fingerprint,
      status: parsed.looksLikeTransfer
          ? CaptureStatus.skipSuggested
          : CaptureStatus.pending,
      sender: sms.sender,
      amountPaise: parsed.amountPaise,
      type: parsed.type,
      merchantRaw: Value(parsed.merchantRaw),
      merchantKey: Value(parsed.merchantKey),
      accountLast4: Value(parsed.accountLast4),
      occurredAt: parsed.occurredAt,
      confidence: Value(parsed.confidence),
      possibleDuplicateOf: Value(duplicateOf),
    );
    final categoryId = rule?.categoryId;
    final held =
        (rule != null && rule.autoAdd
            ? await _heldReason(rule, sms, parsed)
            : null) ??
        (twin ? _twinReason : null);
    if (!autoAdd ||
        rule == null ||
        !rule.autoAdd ||
        categoryId == null ||
        held != null ||
        parsed.looksLikeTransfer ||
        duplicateOf != null) {
      await _db
          .into(_db.pendingCaptures)
          .insert(row.copyWith(heldReason: Value(held)));
      return _Outcome.pending;
    }
    final txId = await _insertSmsTransaction(
      amountPaise: parsed.amountPaise,
      type: parsed.type,
      categoryId: categoryId,
      accountId: await linkedAccountId(parsed.accountLast4),
      payee: parsed.merchantRaw,
      occurredAt: parsed.occurredAt,
    );
    await _db
        .into(_db.pendingCaptures)
        .insert(
          row.copyWith(
            status: const Value(CaptureStatus.autoAdded),
            transactionId: Value(txId),
          ),
        );
    return _Outcome.autoAdded;
  }

  static final _routedSender = RegExp(r'^[A-Za-z]{2}-');

  /// Sender IDs are spoofable, so a trusted merchant auto-adds only from
  /// the sender it was trusted on, with an operator route prefix (AX-, VM-)
  /// as real bank alerts carry, and at a familiar size.
  Future<String?> _heldReason(
    MerchantRule rule,
    RawSms sms,
    ParsedCapture parsed,
  ) async {
    if (rule.trustedSender != senderHeader(sms.sender) ||
        !_routedSender.hasMatch(sms.sender.trim())) {
      return 'New sender for this merchant';
    }
    if (parsed.amountPaise > rule.maxConfirmedPaise * 10) {
      return 'Much larger than usual';
    }
    // The rule was trusted on one direction: a refund or a friend paying
    // back must not be filed under an expense-only category unseen.
    final categoryId = rule.categoryId;
    final category = categoryId == null
        ? null
        : await _db.categoryRepository.getById(categoryId);
    if (category != null && !_fits(category.kind, parsed.type)) {
      return 'Not the usual direction for this merchant';
    }
    return null;
  }

  bool _fits(CategoryKind kind, TransactionType type) =>
      kind == CategoryKind.both ||
      (kind == CategoryKind.expense) == (type == TransactionType.expense);

  /// Clears raw SMS text left by older builds, which stored it on Pending
  /// rows. Cheap: touches only rows that still have it, and wakes no
  /// watchers since nothing reads the column.
  Future<void> purgeRawText() => _db.customUpdate(
    'UPDATE pending_captures SET raw_text = NULL WHERE raw_text IS NOT NULL',
  );

  /// Inbox rows (pending and skip-suggested), newest first.
  Stream<List<PendingCapture>> watchPending() =>
      (_db.select(_db.pendingCaptures)
            ..where((p) => p.status.isInValues(_inbox))
            ..orderBy([(p) => OrderingTerm.desc(p.occurredAt)]))
          .watch();

  Stream<int> watchPendingCount() => watchPending().map((rows) => rows.length);

  /// Auto-added in the last week, newest first, so each can be undone.
  Stream<List<PendingCapture>> watchRecentAutoAdded() {
    final since = DateTime.now().subtract(const Duration(days: 7));
    return (_db.select(_db.pendingCaptures)
          ..where(
            (p) =>
                p.status.equalsValue(CaptureStatus.autoAdded) &
                p.occurredAt.isBiggerOrEqualValue(since),
          )
          ..orderBy([(p) => OrderingTerm.desc(p.occurredAt)]))
        .watch();
  }

  /// Merchant rule's category, else the receipt parser's merchant hints.
  Future<int?> suggestCategoryId(PendingCapture capture) async {
    final ruleCategory = (await _rule(capture.merchantKey))?.categoryId;
    if (ruleCategory != null) return ruleCategory;
    final hint = merchantCategoryHint(
      '${capture.merchantRaw ?? ''} ${capture.merchantKey ?? ''}',
    );
    return resolveCategoryId(hint, await _db.categoryRepository.getAll());
  }

  /// The Stax account remembered for a bank account's last 4 digits.
  Future<int?> linkedAccountId(String? last4) async {
    if (last4 == null) return null;
    final link = await (_db.select(
      _db.captureAccountLinks,
    )..where((l) => l.last4.equals(last4))).getSingleOrNull();
    return link?.accountId;
  }

  /// Creates the transaction (source sms), closes the capture, learns the
  /// merchant's category (and auto-add when [trustMerchant]) and remembers
  /// the account for the last-4. All in one transaction. Returns the new
  /// transaction id.
  Future<int> confirm(
    int id, {
    required int categoryId,
    int? accountId,
    String? payee,
    String? note,
    int? amountPaise,
    TransactionType? type,
    DateTime? occurredAt,
    List<int> tagIds = const [],
    bool trustMerchant = false,
  }) {
    return _db.transaction(() async {
      final capture = await _inboxRow(id);
      final txId = await _insertSmsTransaction(
        amountPaise: amountPaise ?? capture.amountPaise,
        type: type ?? capture.type,
        categoryId: categoryId,
        accountId: accountId ?? await linkedAccountId(capture.accountLast4),
        payee: payee ?? capture.merchantRaw,
        note: note,
        occurredAt: occurredAt ?? capture.occurredAt,
        tagIds: tagIds,
      );
      await _close(id, CaptureStatus.confirmed, transactionId: txId);
      final key = capture.merchantKey;
      if (key != null) {
        final rule = await _rule(key);
        final amount = amountPaise ?? capture.amountPaise;
        await _upsertRule(
          key,
          MerchantRuleKind.category,
          categoryId: categoryId,
          // Confirming with the switch off never un-trusts a merchant.
          autoAdd: trustMerchant || (rule?.autoAdd ?? false),
          trustedSender: trustMerchant ? senderHeader(capture.sender) : null,
          maxConfirmedPaise: max(amount, rule?.maxConfirmedPaise ?? 0),
        );
      }
      final last4 = capture.accountLast4;
      if (accountId != null && last4 != null) {
        await _db
            .into(_db.captureAccountLinks)
            .insertOnConflictUpdate(
              CaptureAccountLinksCompanion.insert(
                last4: last4,
                accountId: accountId,
              ),
            );
      }
      return txId;
    });
  }

  /// Drops the capture from the inbox.
  Future<void> dismiss(int id) => _close(id, CaptureStatus.dismissed);

  /// [dismiss], plus an ignore rule so this merchant's alerts are skipped.
  Future<void> markNotTransaction(int id) {
    return _db.transaction(() async {
      final capture = await _inboxRow(id);
      await _close(id, CaptureStatus.dismissed);
      final key = capture.merchantKey;
      if (key != null) await _upsertRule(key, MerchantRuleKind.ignore);
    });
  }

  /// Deletes an auto-added transaction, returns the capture to the inbox
  /// and stops auto-adding for that merchant.
  Future<void> undoAutoAdd(int id) {
    return _db.transaction(() async {
      final capture = await _byId(id);
      if (capture.status != CaptureStatus.autoAdded) {
        throw StateError('undoAutoAdd: capture $id was not auto-added');
      }
      final txId = capture.transactionId;
      if (txId != null) await _db.transactionRepository.deleteTransaction(txId);
      await _write(
        id,
        const PendingCapturesCompanion(
          status: Value(CaptureStatus.pending),
          transactionId: Value(null),
        ),
      );
      final key = capture.merchantKey;
      if (key != null) {
        await (_db.update(_db.merchantRules)
              ..where((r) => r.merchantKey.equals(key)))
            .write(const MerchantRulesCompanion(autoAdd: Value(false)));
      }
    });
  }

  Future<PendingCapture> _byId(int id) => (_db.select(
    _db.pendingCaptures,
  )..where((p) => p.id.equals(id))).getSingle();

  Future<void> _write(int id, PendingCapturesCompanion entry) => (_db.update(
    _db.pendingCaptures,
  )..where((p) => p.id.equals(id))).write(entry);

  Future<PendingCapture> _inboxRow(int id) async {
    final capture = await _byId(id);
    if (!_inbox.contains(capture.status)) {
      throw StateError('CaptureService: capture $id is not in the inbox');
    }
    return capture;
  }

  /// Leaves the inbox (and nulls any legacy raw text).
  Future<void> _close(int id, CaptureStatus status, {int? transactionId}) =>
      _write(
        id,
        PendingCapturesCompanion(
          status: Value(status),
          rawText: const Value(null),
          transactionId: Value.absentIfNull(transactionId),
        ),
      );

  Future<int> _insertSmsTransaction({
    required int amountPaise,
    required TransactionType type,
    required int categoryId,
    required int? accountId,
    required String? payee,
    String? note,
    required DateTime occurredAt,
    List<int> tagIds = const [],
  }) => _db.transactionRepository.createWithTags(
    TransactionsCompanion.insert(
      amountPaise: amountPaise,
      type: type,
      categoryId: categoryId,
      accountId: Value(accountId),
      payee: Value(payee),
      note: Value(note),
      occurredAt: occurredAt,
      source: const Value(TransactionSource.sms),
    ),
    tagIds,
  );

  /// Every merchant rule, A to Z (Settings > Auto-capture > Merchant rules).
  Stream<List<MerchantRule>> watchRules() => (_db.select(
    _db.merchantRules,
  )..orderBy([(r) => OrderingTerm.asc(r.merchantKey)])).watch();

  /// Turning auto-add on still needs the trusted sender and amount guard.
  Future<void> setAutoAdd(String merchantKey, bool autoAdd) =>
      (_db.update(
        _db.merchantRules,
      )..where((r) => r.merchantKey.equals(merchantKey))).write(
        MerchantRulesCompanion(
          autoAdd: Value(autoAdd),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// Forgets a merchant: its next alert waits in Pending again.
  Future<void> deleteRule(String merchantKey) => (_db.delete(
    _db.merchantRules,
  )..where((r) => r.merchantKey.equals(merchantKey))).go();

  Future<MerchantRule?> _rule(String? key) async {
    if (key == null) return null;
    return (_db.select(
      _db.merchantRules,
    )..where((r) => r.merchantKey.equals(key))).getSingleOrNull();
  }

  Future<void> _upsertRule(
    String key,
    MerchantRuleKind kind, {
    int? categoryId,
    bool autoAdd = false,
    String? trustedSender,
    int? maxConfirmedPaise,
  }) => _db
      .into(_db.merchantRules)
      .insertOnConflictUpdate(
        MerchantRulesCompanion.insert(
          merchantKey: key,
          kind: kind,
          categoryId: Value(categoryId),
          autoAdd: Value(autoAdd),
          trustedSender: Value.absentIfNull(trustedSender),
          maxConfirmedPaise: Value.absentIfNull(maxConfirmedPaise),
          updatedAt: Value(DateTime.now()),
        ),
      );

  static const _twinWindow = Duration(minutes: 5);
  static const _twinReason = 'Matches another alert here';

  /// An inbox alert for the same amount and direction within minutes, on a
  /// compatible account: the same payment reported by two senders (a bank
  /// and a wallet) or by live capture and the inbox import. Flagged, never
  /// dropped, since two real purchases can look alike.
  Future<bool> _hasInboxTwin(ParsedCapture parsed) async {
    final near =
        await (_db.select(_db.pendingCaptures)..where(
              (p) =>
                  p.status.isInValues(_inbox) &
                  p.amountPaise.equals(parsed.amountPaise) &
                  p.type.equalsValue(parsed.type) &
                  p.occurredAt.isBetweenValues(
                    parsed.occurredAt.subtract(_twinWindow),
                    parsed.occurredAt.add(_twinWindow),
                  ),
            ))
            .get();
    final last4 = parsed.accountLast4;
    return near.any(
      (p) => last4 == null || p.accountLast4 == null || p.accountLast4 == last4,
    );
  }

  /// An existing transaction with the same amount and type within a day.
  Future<int?> _possibleDuplicate(ParsedCapture parsed) async {
    const window = Duration(days: 1);
    final match =
        await (_db.select(_db.transactions)
              ..where(
                (t) =>
                    t.amountPaise.equals(parsed.amountPaise) &
                    t.type.equalsValue(parsed.type) &
                    t.occurredAt.isBetweenValues(
                      parsed.occurredAt.subtract(window),
                      parsed.occurredAt.add(window),
                    ),
              )
              ..limit(1))
            .getSingleOrNull();
    return match?.id;
  }
}
