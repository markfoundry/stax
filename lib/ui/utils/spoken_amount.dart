import 'currency.dart';
import 'formatters.dart';

/// An amount as a screen reader should say it: "10,998 rupees" for INR (the
/// symbol is dropped, not read as "rupee sign"), "1,234 USD" for the rest.
String spokenAmount(int minorUnits, {Currency currency = defaultCurrency}) {
  final text = formatRupees(
    minorUnits,
    currency: currency,
  ).replaceFirst(currency.symbol, '');
  final unit = currency.code == 'INR' ? 'rupees' : currency.code;
  return '$text $unit';
}
