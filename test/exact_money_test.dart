import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/utils/exact_money.dart';

void main() {
  test('whole amounts read like formatRupees', () {
    expect(formatRupeesExact(16500), '₹165');
    expect(formatRupeesExact(100), '₹1');
    expect(formatRupeesExact(12345600), '₹1,23,456');
  });

  test('a fraction is kept, never rounded into the whole', () {
    expect(formatRupeesExact(3333), '₹33.33');
    expect(formatRupeesExact(3399), '₹33.99');
    expect(formatRupeesExact(10005), '₹100.05');
    expect(formatRupeesExact(12345650), '₹1,23,456.50');
  });

  test('under one unit shows the paise', () {
    expect(formatRupeesExact(5), '₹0.05');
    expect(formatRupeesExact(50), '₹0.50');
  });

  test('uses the currency symbol and grouping', () {
    final usd = currencyForCode('USD');
    expect(formatRupeesExact(12345650, currency: usd), '\$123,456.50');
    expect(formatRupeesExact(1000, currency: usd), '\$10');
  });
}
