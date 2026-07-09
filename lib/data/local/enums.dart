/// Enum types used by the drift schema. Each is stored as an INTEGER
/// (its Dart index) via drift's `intEnum<T>()` column builder.
library;

/// Whether a category applies to expenses, income, or both.
enum CategoryKind { expense, income, both }

/// Whether a transaction (or recurring rule) is money going out or in.
enum TransactionType { expense, income }

/// How a transaction was created.
enum TransactionSource { manual, scan, share }

/// The period a budget is tracked over. Only `monthly` exists today, but
/// this is kept as an enum so new period types don't require a schema
/// migration later.
enum BudgetPeriodType { monthly }

/// How often a recurring rule fires.
enum RecurringFrequency { daily, weekly, monthly, yearly }
