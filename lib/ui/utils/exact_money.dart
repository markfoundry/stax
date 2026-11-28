import 'currency.dart';
import 'formatters.dart';

/// [minorUnits] in [currency] with its paise kept, grouped like
/// [formatRupees]: 16500 -> "₹165", 3333 -> "₹33.33", 12345650 -> "₹1,23,456.50".
///
/// [formatRupees] rounds to whole units from one unit up, which is right for
/// a total on Home but would show a live sum such as 100 / 3 as "₹33". All
/// integer maths, no double of the fraction.
String formatRupeesExact(
  int minorUnits, {
  Currency currency = defaultCurrency,
}) {
  if (minorUnits < 100) return formatRupees(minorUnits, currency: currency);
  final fraction = minorUnits % 100;
  final whole = formatRupees(minorUnits - fraction, currency: currency);
  return fraction == 0
      ? whole
      : '$whole.${fraction.toString().padLeft(2, '0')}';
}
