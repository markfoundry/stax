/// Enum types used by the drift schema. Each is stored as an INTEGER
/// (its Dart index) via drift's `intEnum<T>()` column builder.
library;

/// Whether a category applies to expenses, income, or both. Append only:
/// stored by index.
enum CategoryKind { expense, income, both }

/// Whether a transaction (or recurring rule) is money going out or in. Append
/// only: stored by index.
enum TransactionType { expense, income }

/// How a transaction was created. Append only: stored by index.
enum TransactionSource { manual, scan, share, sms }

/// Lifecycle of an SMS capture. Append only: stored by index.
enum CaptureStatus { pending, confirmed, dismissed, skipSuggested, autoAdded }

/// What a learned merchant rule does: suggest a category, or ignore the
/// merchant's alerts entirely ("Not a transaction"). Append only: stored by
/// index.
enum MerchantRuleKind { category, ignore }

/// The period a budget is tracked over. Only `monthly` exists today, but
/// this is kept as an enum so new period types don't require a schema
/// migration later. Append only: stored by index.
enum BudgetPeriodType { monthly }

/// How often a recurring rule fires. Append only: stored by index.
enum RecurringFrequency { daily, weekly, monthly, yearly }
