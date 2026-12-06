import 'package:drift/drift.dart';

import 'enums.dart';

/// Spending/income categories (Food & Dining, Transport, ...).
@DataClassName('Category')
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 64)();

  /// Hex color, e.g. `#FF7043`.
  TextColumn get color => text()();

  /// Icon lookup key resolved to a widget by the (future) UI layer.
  TextColumn get icon => text()();

  IntColumn get kind => intEnum<CategoryKind>()();

  /// Manual ordering for list/menu display.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

/// Money sources/destinations (Cash, UPI, Card, Bank, ...).
@DataClassName('Account')
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 64)();

  /// Free-form account type, e.g. `cash`, `upi`, `card`, `bank`.
  TextColumn get type => text()();
  TextColumn get color => text()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

/// A single money movement: an expense or income entry.
@DataClassName('Transaction')
/// Indexed on `occurred_at`: every list and total reads a date window
/// (a month, a filter range) newest first, and without the index each of
/// those is a full table scan plus a sort.
@TableIndex(name: 'transactions_occurred_at', columns: {#occurredAt})
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Amount in paise (1/100 rupee) so all math stays in integers.
  IntColumn get amountPaise => integer()();

  IntColumn get type => intEnum<TransactionType>()();

  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.restrict)();

  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  TextColumn get payee => text().nullable()();
  TextColumn get note => text().nullable()();

  /// When the transaction actually happened (user-editable).
  DateTimeColumn get occurredAt => dateTime()();

  /// When the row was inserted (system-set, immutable).
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  /// Bumped on every edit.
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  IntColumn get source => intEnum<TransactionSource>().withDefault(
    Constant(TransactionSource.manual.index),
  )();

  /// Path to a scanned receipt image, if any.
  TextColumn get receiptPath => text().nullable()();

  /// Set when this transaction was materialized from a recurring rule.
  IntColumn get recurringRuleId => integer().nullable().references(
    RecurringRules,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// An expense the user kept out of the budget (a one-off, a reimbursed
  /// bill). It still counts in Spent totals, Activity and Insights; only the
  /// budget figures (Budgets, Left to spend, pace, alerts, the widget ring)
  /// leave it out. Only ever set on expenses.
  BoolColumn get excludeFromBudget =>
      boolean().withDefault(const Constant(false))();
}

/// A spend cap for a category (or overall, when [categoryId] is null) over
/// a period.
@DataClassName('Budget')
class Budgets extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Null means "overall" budget covering every category.
  IntColumn get categoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.cascade,
  )();

  IntColumn get amountPaise => integer()();

  IntColumn get periodType => intEnum<BudgetPeriodType>().withDefault(
    Constant(BudgetPeriodType.monthly.index),
  )();

  /// First day of the budgeted period, e.g. 2026-07-01 for a monthly budget.
  DateTimeColumn get periodStart => dateTime()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  List<Set<Column>> get uniqueKeys => [
    {categoryId, periodStart},
  ];
}

/// A template that periodically materializes into a [Transactions] row.
@DataClassName('RecurringRule')
class RecurringRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get amountPaise => integer()();
  IntColumn get type => intEnum<TransactionType>()();

  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.restrict)();

  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  TextColumn get payee => text().nullable()();
  TextColumn get note => text().nullable()();

  IntColumn get frequency => intEnum<RecurringFrequency>()();

  /// Fire every [interval] units of [frequency], e.g. every 2 weeks.
  IntColumn get interval => integer().withDefault(const Constant(1))();

  /// Next time this rule should generate a transaction.
  DateTimeColumn get nextRunAt => dateTime()();

  /// Day-of-month this rule is anchored to, for monthly/yearly frequencies.
  ///
  /// Needed because a month can be too short to hold the anchor: a rule on
  /// the 31st has to fire on the 28th in February but must return to the
  /// 31st in March. Advancing from the previous occurrence alone can't
  /// express that - it ratchets the day down to 28 permanently. Null on
  /// rules created before this column existed and on daily/weekly rules,
  /// where it's meaningless; callers fall back to `nextRunAt.day`.
  IntColumn get anchorDay => integer().nullable()();

  /// Stop generating transactions after this date, if set.
  DateTimeColumn get endAt => dateTime().nullable()();

  BoolColumn get active => boolean().withDefault(const Constant(true))();
}

/// A user-defined label that can be attached to transactions.
@DataClassName('Tag')
class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 64)();
  TextColumn get color => text()();
}

/// M:N join between [Transactions] and [Tags].
@DataClassName('TransactionTag')
class TransactionTags extends Table {
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get tagId =>
      integer().references(Tags, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {transactionId, tagId};
}

/// App-wide preferences. A single row, id fixed at 1 - there's no
/// multi-profile support, so this is a settings blob rather than a normal
/// entity table.
@DataClassName('AppSettings')
class Settings extends Table {
  IntColumn get id => integer()();

  /// Shown in Home's greeting/avatar. Null until onboarding (or Profile) sets it.
  TextColumn get displayName => text().nullable()();

  TextColumn get currencyCode => text().withDefault(const Constant('INR'))();

  IntColumn get monthStartDay => integer().withDefault(const Constant(1))();

  /// `'system' | 'light' | 'dark'`.
  TextColumn get themeMode => text().withDefault(const Constant('dark'))();

  BoolColumn get onboardingComplete =>
      boolean().withDefault(const Constant(false))();

  /// Whether an over-budget notification fires when a budget is exceeded.
  BoolColumn get budgetAlertsEnabled =>
      boolean().withDefault(const Constant(true))();

  /// Whether upcoming recurring bills get a reminder notification.
  BoolColumn get billRemindersEnabled =>
      boolean().withDefault(const Constant(true))();

  /// How many days before a bill is due its reminder notification fires.
  IntColumn get billReminderLeadDays =>
      integer().withDefault(const Constant(1))();

  /// Opt-in SMS auto-capture. Off until the user enables it in Settings.
  BoolColumn get smsCaptureEnabled =>
      boolean().withDefault(const Constant(false))();

  /// When the one-time "Import last 90 days" ran, if ever.
  DateTimeColumn get smsHistoryImportedAt => dateTime().nullable()();

  /// Whether the Add screen's pad has the + - x / = keys. Off gives a basic
  /// numpad: digits, point, 00 and backspace.
  BoolColumn get calculatorPad => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A savings target the user is putting money toward (e.g. "New laptop").
@DataClassName('SavingsGoal')
class SavingsGoals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 64)();

  /// Target amount in paise (1/100 rupee).
  IntColumn get targetPaise => integer()();

  /// Amount put toward the goal so far, in paise.
  IntColumn get savedPaise => integer().withDefault(const Constant(0))();

  /// Optional target date to hit [targetPaise] by.
  DateTimeColumn get deadline => dateTime().nullable()();

  /// Hex color, e.g. `#FF7043`.
  TextColumn get color => text()();

  /// Icon lookup key resolved to a widget by the (future) UI layer.
  TextColumn get icon => text()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
}

/// A bank alert parsed from SMS. Rows stay after confirm/dismiss so the
/// unique [fingerprint] blocks the same alert from coming back.
@DataClassName('PendingCapture')
class PendingCaptures extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get fingerprint => text().unique()();
  IntColumn get status => intEnum<CaptureStatus>()();

  /// The SMS text, kept only while the row is pending and nulled on
  /// confirm/dismiss. Never exported.
  TextColumn get rawText => text().nullable()();
  TextColumn get sender => text()();
  IntColumn get amountPaise => integer()();
  IntColumn get type => intEnum<TransactionType>()();
  TextColumn get merchantRaw => text().nullable()();
  TextColumn get merchantKey => text().nullable()();
  TextColumn get accountLast4 => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  RealColumn get confidence => real().withDefault(const Constant(0))();

  /// An existing transaction with the same amount and type within a day.
  IntColumn get possibleDuplicateOf => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The transaction created on confirm or auto-add.
  IntColumn get transactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Why a trusted merchant's alert waits here instead of auto-adding.
  TextColumn get heldReason => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
}

/// Learned per-merchant behavior, keyed by normalized merchant name or VPA.
@DataClassName('MerchantRule')
class MerchantRules extends Table {
  TextColumn get merchantKey => text()();
  IntColumn get kind => intEnum<MerchantRuleKind>()();
  IntColumn get categoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Later captures from this merchant skip Pending.
  BoolColumn get autoAdd => boolean().withDefault(const Constant(false))();

  /// Sender header (HDFCBK in AX-HDFCBK) seen when trust was granted; an
  /// auto-add needs the same one.
  TextColumn get trustedSender => text().nullable()();

  /// Largest confirmed amount; auto-add stops above 10x this.
  IntColumn get maxConfirmedPaise => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {merchantKey};
}

/// Bank account last-4 digits mapped to a Stax account, remembered on the
/// first confirm that names an account.
@DataClassName('CaptureAccountLink')
class CaptureAccountLinks extends Table {
  TextColumn get last4 => text()();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {last4};
}
