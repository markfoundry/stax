import 'package:flutter/foundation.dart';

/// Digit-grouping convention for a currency's whole-unit amounts - see
/// `_groupIndian`/`_groupWestern` in formatters.dart.
enum CurrencyGrouping { indian, western }

/// A currency the app can display amounts in: its ISO 4217 [code], display
/// [symbol], full [name], and [grouping]. Deliberately small - just enough
/// for formatters.dart to render an amount correctly.
@immutable
class Currency {
  final String code;
  final String symbol;
  final String name;
  final CurrencyGrouping grouping;

  const Currency({
    required this.code,
    required this.symbol,
    required this.name,
    required this.grouping,
  });

  @override
  bool operator ==(Object other) => other is Currency && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// The app's original (and still only fully-supported) currency - kept as
/// formatters.dart's fallback so omitting the `currency` argument matches
/// the app's pre-multi-currency behavior exactly.
const defaultCurrency = Currency(
  code: 'INR',
  symbol: '₹',
  name: 'Indian Rupee',
  grouping: CurrencyGrouping.indian,
);

/// Picker list for onboarding/Settings/Profile, INR first.
const supportedCurrencies = <Currency>[
  defaultCurrency,
  Currency(
    code: 'USD',
    symbol: '\$',
    name: 'US Dollar',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'EUR',
    symbol: '€',
    name: 'Euro',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'GBP',
    symbol: '£',
    name: 'British Pound',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'AED',
    symbol: 'AED',
    name: 'UAE Dirham',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'AUD',
    symbol: 'A\$',
    name: 'Australian Dollar',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'CAD',
    symbol: 'C\$',
    name: 'Canadian Dollar',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'SGD',
    symbol: 'S\$',
    name: 'Singapore Dollar',
    grouping: CurrencyGrouping.western,
  ),
  Currency(
    code: 'JPY',
    symbol: '¥',
    name: 'Japanese Yen',
    grouping: CurrencyGrouping.western,
  ),
];

/// Resolves a stored `currencyCode` (e.g. from [AppSettings]) to a
/// [Currency], falling back to [defaultCurrency] for anything not in
/// [supportedCurrencies] (should only happen if the code was ever hand-
/// edited outside the app).
Currency currencyForCode(String code) => supportedCurrencies.firstWhere(
  (c) => c.code == code,
  orElse: () => defaultCurrency,
);
