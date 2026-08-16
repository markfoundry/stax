import 'package:flutter_test/flutter_test.dart';
import 'package:stax/utils/money_parse.dart';

void main() {
  group('parseMoneyToMinorUnits', () {
    test('plain integers and decimals', () {
      expect(parseMoneyToMinorUnits('0'), 0);
      expect(parseMoneyToMinorUnits('5'), 500);
      expect(parseMoneyToMinorUnits('12.34'), 1234);
      expect(parseMoneyToMinorUnits('12.3'), 1230);
      expect(parseMoneyToMinorUnits('0.99'), 99);
    });

    // The 100x bug: every amount field stripped the comma keystroke by
    // keystroke, so a comma-decimal user typing 1,50 silently saved 150.
    test('comma as the decimal separator', () {
      expect(parseMoneyToMinorUnits('1,50'), 150);
      expect(parseMoneyToMinorUnits('12,34'), 1234);
      expect(parseMoneyToMinorUnits('0,99'), 99);
      expect(parseMoneyToMinorUnits('1,5'), 150);
    });

    // The 1000x bug: CSV import deleted the comma and glued the dot-groups
    // together, so 1.234,56 imported as 1.23.
    test('European grouping with comma decimal', () {
      expect(parseMoneyToMinorUnits('1.234,56'), 123456);
      expect(parseMoneyToMinorUnits('12.345,67'), 1234567);
      expect(parseMoneyToMinorUnits('1.234'), 123400);
      expect(parseMoneyToMinorUnits('1.234.567'), 123456700);
    });

    test('US/India grouping with dot decimal', () {
      expect(parseMoneyToMinorUnits('1,234.56'), 123456);
      expect(parseMoneyToMinorUnits('12,345.67'), 1234567);
      expect(parseMoneyToMinorUnits('1,234'), 123400);
      expect(parseMoneyToMinorUnits('1,23,456'), 12345600); // lakh grouping
    });

    test('currency symbols and whitespace are ignored', () {
      expect(parseMoneyToMinorUnits('  12.34  '), 1234);
      expect(parseMoneyToMinorUnits(r'$12.34'), 1234);
      expect(parseMoneyToMinorUnits('12.34 USD'), 1234);
      expect(parseMoneyToMinorUnits('1 234,56'), 123456);
    });

    test('rounds to the nearest paise rather than truncating', () {
      // Four-plus digits after the separator can only be a fraction, so
      // these avoid the deliberate three-digit grouping ambiguity below.
      expect(parseMoneyToMinorUnits('1.2349'), 123);
      expect(parseMoneyToMinorUnits('1.2350'), 124);
      // A grouping run never starts with a zero group, so this stays a
      // fraction despite the three-digit tail.
      expect(parseMoneyToMinorUnits('0.005'), 1);
    });

    test('a three-digit tail is read as grouping, not a fraction', () {
      // Genuinely ambiguous: 1.234 is 1234 in Europe and 1.234 in the US.
      // Money is conventionally written to two decimals, so a three-digit
      // tail is far more likely a thousands group. Documented, not
      // accidental.
      expect(parseMoneyToMinorUnits('1.239'), 123900);
      expect(parseMoneyToMinorUnits('1,239'), 123900);
    });

    test('rejects non-numbers', () {
      expect(parseMoneyToMinorUnits(''), isNull);
      expect(parseMoneyToMinorUnits('   '), isNull);
      expect(parseMoneyToMinorUnits('abc'), isNull);
      expect(parseMoneyToMinorUnits('.'), isNull);
      expect(parseMoneyToMinorUnits(','), isNull);
    });

    test('a leading separator still parses as a fraction', () {
      expect(parseMoneyToMinorUnits('.5'), 50);
      expect(parseMoneyToMinorUnits(',5'), 50);
    });

    test('large amounts stay exact', () {
      expect(parseMoneyToMinorUnits('99999999.99'), 9999999999);
    });
  });
}
