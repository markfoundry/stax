import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/utils/formatters.dart';

const _usd = Currency(
  code: 'USD',
  symbol: '\$',
  name: 'US Dollar',
  grouping: CurrencyGrouping.western,
);

void main() {
  group('currency lookup', () {
    test('currencyForCode resolves a known code', () {
      expect(currencyForCode('USD').symbol, '\$');
    });

    test('currencyForCode falls back to INR for an unknown code', () {
      expect(currencyForCode('XYZ'), defaultCurrency);
    });
  });

  group('formatRupees (INR default - existing behavior)', () {
    test('groups with Indian 2-2-3 and no decimals', () {
      expect(formatRupees(4238000), '₹42,380');
      expect(formatRupees(123456700), '₹12,34,567');
    });

    test('never rounds: the paise are shown', () {
      expect(formatRupees(4999), '₹49.99');
      expect(formatRupees(19950), '₹199.50');
      expect(formatRupees(12345650), '₹1,23,456.50');
    });
  });

  group('formatRupees (other currencies)', () {
    test('USD uses its symbol and Western 3-3-3 grouping', () {
      expect(formatRupees(123456700, currency: _usd), '\$1,234,567');
    });

    test(
      'a 5-digit amount only differs from Indian grouping past 5 digits',
      () {
        // Same digits, different comma placement once there's a 6th+ digit.
        expect(formatRupees(4238000, currency: _usd), '\$42,380');
      },
    );
  });

  group('formatSignedRupees', () {
    test('uses a minus sign (not a hyphen) for expenses, default currency', () {
      expect(formatSignedRupees(48000, isIncome: false), '−₹480');
    });

    test('uses a plus sign for income, with an explicit currency', () {
      expect(
        formatSignedRupees(48000, isIncome: true, currency: _usd),
        '+\$480',
      );
    });
  });

  group('formatSignedAmount', () {
    test('an expense reads with a minus, income with a plus', () {
      expect(formatSignedAmount(156000, TransactionType.expense), '−₹1,560');
      expect(formatSignedAmount(9500000, TransactionType.income), '+₹95,000');
    });

    test('is exactly formatSignedRupees for the same kind', () {
      for (final paise in [0, 5, 50, 48000, 123456789]) {
        expect(
          formatSignedAmount(paise, TransactionType.expense),
          formatSignedRupees(paise, isIncome: false),
        );
        expect(
          formatSignedAmount(paise, TransactionType.income),
          formatSignedRupees(paise, isIncome: true),
        );
      }
    });

    test('the type decides the sign, never the stored value', () {
      expect(formatSignedAmount(-48000, TransactionType.expense), '−₹480');
      expect(formatSignedAmount(-48000, TransactionType.income), '+₹480');
    });

    test('keeps sub-unit amounts and follows the currency', () {
      expect(formatSignedAmount(50, TransactionType.expense), '−₹0.50');
      expect(
        formatSignedAmount(123456, TransactionType.income, currency: _usd),
        '+\$1,234.56',
      );
    });
  });

  group('formatMonthLabel', () {
    test('drops the year inside the current year', () {
      expect(formatMonthLabel(2026, 11, currentYear: 2026), 'November');
      expect(formatMonthLabel(2026, 1, currentYear: 2026), 'January');
    });

    test('keeps the year for any other year', () {
      expect(formatMonthLabel(2025, 12, currentYear: 2026), 'December 2025');
      expect(formatMonthLabel(2024, 2, currentYear: 2026), 'February 2024');
    });
  });

  group('formatRupeesCompact (INR default - existing behavior)', () {
    test('under 1,000 shows the full amount', () {
      expect(formatRupeesCompact(48000), '₹480');
    });

    test('thousands abbreviate with "k"', () {
      expect(formatRupeesCompact(190000), '₹1.9k');
      expect(formatRupeesCompact(4240000), '₹42.4k');
    });

    test('lakhs abbreviate with "L"', () {
      expect(formatRupeesCompact(123000000), '₹12.3L');
    });
  });

  group('formatRupeesCompact (Western grouping)', () {
    test('under 1,000 shows the full amount', () {
      expect(formatRupeesCompact(40000, currency: _usd), '\$400');
    });

    test('thousands abbreviate with "k" up to a million', () {
      expect(formatRupeesCompact(190000, currency: _usd), '\$1.9k');
    });

    test('a million or more abbreviates with "M", not "L"', () {
      expect(formatRupeesCompact(250000000, currency: _usd), '\$2.5M');
    });
  });

  group('negative amounts stay visible', () {
    // .abs() used to swallow the sign, so -19950 formatted as "₹200" -
    // identical to a genuine credit. A savings-goal over-withdrawal or a
    // bad import can produce a negative, and hiding it is worse than
    // showing it.
    test('formatRupees shows a minus', () {
      expect(formatRupees(-19950), '−₹199.50');
      expect(formatRupees(-100), '−₹1');
      expect(formatRupees(19950), '₹199.50');
    });

    test('formatRupeesCompact shows a minus', () {
      expect(formatRupeesCompact(-4238000), '−₹42.4k');
      expect(formatRupeesCompact(4238000), '₹42.4k');
    });

    test('formatSignedRupees does not double up the sign', () {
      expect(formatSignedRupees(-48000, isIncome: false), '−₹480');
      expect(formatSignedRupees(48000, isIncome: false), '−₹480');
      expect(formatSignedRupees(48000, isIncome: true), '+₹480');
    });
  });

  group('amounts under one whole unit keep their decimals', () {
    test('1 to 99 paise never read as zero or round up', () {
      expect(formatRupees(1), '₹0.01');
      expect(formatRupees(5), '₹0.05');
      expect(formatRupees(49), '₹0.49');
      expect(formatRupees(50), '₹0.50');
      expect(formatRupees(99), '₹0.99');
    });

    test('negatives keep the minus', () {
      expect(formatRupees(-1), '−₹0.01');
      expect(formatRupees(-50), '−₹0.50');
      expect(formatRupees(-99), '−₹0.99');
    });

    test('zero stays "₹0" and 100 paise stays "₹1"', () {
      expect(formatRupees(0), '₹0');
      expect(formatRupees(100), '₹1');
      expect(formatRupees(-100), '−₹1');
    });

    test('from one unit up the paise stay too', () {
      expect(formatRupees(101), '₹1.01');
      expect(formatRupees(149), '₹1.49');
      expect(formatRupees(150), '₹1.50');
      expect(formatRupees(4999), '₹49.99');
      expect(formatRupees(123456700), '₹12,34,567');
    });

    test('uses the active currency symbol', () {
      expect(formatRupees(5, currency: _usd), '\$0.05');
    });

    test('formatSignedRupees follows', () {
      expect(formatSignedRupees(5, isIncome: true), '+₹0.05');
      expect(formatSignedRupees(50, isIncome: false), '−₹0.50');
    });
  });

  group('exact money on rows and totals', () {
    test('a 199.50 expense is not shown as 200', () {
      expect(formatSignedAmount(19950, TransactionType.expense), '−₹199.50');
      expect(formatSignedRupees(19950, isIncome: true), '+₹199.50');
    });

    test('rows add up to the total printed above them', () {
      // Three 33.33 rows used to read "₹33" each under a "₹100" total.
      expect(formatRupees(3333), '₹33.33');
      expect(formatRupees(3333 * 3), '₹99.99');
    });

    test('a single trailing zero is kept: 199.5 reads 199.50', () {
      expect(formatRupees(19950), '₹199.50');
      expect(formatRupees(19905), '₹199.05');
    });

    test('a currency written without decimals prints whole amounts bare', () {
      final jpy = currencyForCode('JPY');
      expect(formatRupees(120000, currency: jpy), '¥1,200');
      expect(
        formatSignedRupees(120000, isIncome: false, currency: jpy),
        '−¥1,200',
      );
    });

    test('a stored fraction is never hidden, whatever the currency', () {
      // Every amount is stored in hundredths; the pad lets a yen user type
      // a decimal, so the row has to show it.
      final jpy = currencyForCode('JPY');
      expect(formatRupees(120050, currency: jpy), '¥1,200.50');
    });

    test('every supported currency keeps two minor digits', () {
      for (final currency in supportedCurrencies) {
        expect(
          formatRupees(123456, currency: currency),
          '${currency.symbol}1,234.56',
          reason: currency.code,
        );
      }
    });

    test('no supported currency needs three decimals', () {
      // Amounts are stored in hundredths, so a 3-decimal currency (KWD, BHD,
      // OMR) cannot be represented. Adding one must fail here first.
      const threeDecimal = {'KWD', 'BHD', 'OMR', 'JOD', 'TND'};
      expect(
        supportedCurrencies.where((c) => threeDecimal.contains(c.code)),
        isEmpty,
      );
    });

    test('only the compact form rounds, and its suffix says so', () {
      expect(formatRupeesCompact(4238050), '₹42.4k');
      expect(formatRupeesCompact(19950), '₹199.50');
      expect(formatRupeesCompact(99999), '₹999.99');
      expect(formatRupeesCompact(100000), '₹1k');
    });
  });

  group('avatarInitial', () {
    test('first letter, upper-cased', () {
      expect(avatarInitial('priya'), 'P');
      expect(avatarInitial('  aarav '), 'A');
    });

    test('blank or null has no initial', () {
      expect(avatarInitial(null), isNull);
      expect(avatarInitial(''), isNull);
      expect(avatarInitial('   '), isNull);
    });

    test('an emoji is one initial, not half a surrogate pair', () {
      expect(avatarInitial('😀 Aarav'), '😀');
      expect(avatarInitial('👩‍💻 Dev'), '👩‍💻');
      expect(avatarInitial('🇮🇳 India'), '🇮🇳');
    });

    test('a letter with a combining mark stays whole', () {
      expect(avatarInitial('e\u0301lan'), 'E\u0301');
      expect(avatarInitial('élan'), 'É');
    });
  });
}
