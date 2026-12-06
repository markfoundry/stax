import 'currency.dart';
import 'formatters.dart';

/// [minorUnits] in [currency] with its paise kept: 16500 -> "₹165",
/// 3333 -> "₹33.33", 12345650 -> "₹1,23,456.50".
///
/// [formatRupees] is exact itself now, so this is the same call under the
/// name the amount pad's live sum already uses.
String formatRupeesExact(
  int minorUnits, {
  Currency currency = defaultCurrency,
}) => formatRupees(minorUnits, currency: currency);
