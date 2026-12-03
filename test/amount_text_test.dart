import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/utils/amount_text.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/ui/utils/formatters.dart';

void main() {
  const indian = CurrencyGrouping.indian;
  const western = CurrencyGrouping.western;

  group('groupDigits', () {
    test('Indian is 2-2-3 from the right', () {
      expect(groupDigits('999', indian), '999');
      expect(groupDigits('1000', indian), '1,000');
      expect(groupDigits('12345', indian), '12,345');
      expect(groupDigits('123456', indian), '1,23,456');
      expect(groupDigits('1234567', indian), '12,34,567');
      expect(groupDigits('999999999999', indian), '9,99,99,99,99,999');
    });

    test('Western is 3-3-3 from the right', () {
      expect(groupDigits('1234', western), '1,234');
      expect(groupDigits('1234567', western), '1,234,567');
      expect(groupDigits('999999999999', western), '999,999,999,999');
    });
  });

  group('groupAmountText', () {
    test('a plain number', () {
      expect(groupAmountText('', indian), '');
      expect(groupAmountText('0', indian), '0');
      expect(groupAmountText('1234567', indian), '12,34,567');
      expect(groupAmountText('1234567', western), '1,234,567');
    });

    test('the point and the decimals stay as typed', () {
      expect(groupAmountText('1234.', indian), '1,234.');
      expect(groupAmountText('1234.5', indian), '1,234.5');
      expect(groupAmountText('0.05', indian), '0.05');
      expect(groupAmountText('.5', indian), '.5');
      expect(groupAmountText('12345.678', western), '12,345.678');
    });

    test('every number in a sum is grouped on its own', () {
      expect(groupAmountText('1000+2500', indian), '1,000+2,500');
      expect(
        groupAmountText('120000×3.5−10000', indian),
        '1,20,000×3.5−10,000',
      );
      expect(groupAmountText('1000/4', western), '1,000/4');
    });

    test('already grouped text is regrouped, not doubled', () {
      expect(groupAmountText('1,234,567', indian), '12,34,567');
      expect(groupAmountText('12,34,567', western), '1,234,567');
      expect(groupAmountText('1,2,3,4', indian), '1,234');
    });

    test('ungroupAmountText is the inverse', () {
      for (final text in ['1000+2500', '1234567.5', '0.05', '']) {
        expect(ungroupAmountText(groupAmountText(text, indian)), text);
      }
    });
  });

  group('AmountGroupingFormatter', () {
    const formatter = AmountGroupingFormatter(indian);

    TextEditingValue typed(String text, [int? caret]) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    );

    test('groups and keeps the caret at the end', () {
      final out = formatter.formatEditUpdate(typed('1,23'), typed('1,234'));
      expect(out.text, '1,234');
      expect(out.selection.baseOffset, 5);

      final more = formatter.formatEditUpdate(typed('1,234'), typed('1,2345'));
      expect(more.text, '12,345');
      expect(more.selection.baseOffset, 6);
    });

    test('leaves already grouped text alone', () {
      final value = typed('12,345');
      expect(formatter.formatEditUpdate(value, value), value);
    });

    test('keeps the caret beside the same digit after a mid-text edit', () {
      // "12,345" with a 9 typed after the 2: "129,345" -> "1,29,345".
      final out = formatter.formatEditUpdate(
        typed('12,345'),
        typed('129,345', 3),
      );
      expect(out.text, '1,29,345');
      expect(out.selection.baseOffset, 4);
    });

    test('drops typed commas', () {
      final out = formatter.formatEditUpdate(typed(''), typed('1,2'));
      expect(out.text, '12');
    });
  });
}
