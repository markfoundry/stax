import 'package:flutter_test/flutter_test.dart';
import 'package:stax/utils/amount_expression.dart';

void main() {
  int? paiseOf(String input) => evaluateAmountExpression(input).paise;
  AmountError? errorOf(String input) => evaluateAmountExpression(input).error;

  group('a single number reads as it always did', () {
    test('whole and decimal amounts', () {
      expect(paiseOf('480'), 48000);
      expect(paiseOf('12.5'), 1250);
      expect(paiseOf('12.50'), 1250);
      expect(paiseOf('0.05'), 5);
      expect(paiseOf('.5'), 50);
      expect(paiseOf('7.'), 700);
    });

    test('grouping and comma decimals follow parseMoneyToMinorUnits', () {
      expect(paiseOf('1,234'), 123400);
      expect(paiseOf('1,50'), 150);
      expect(paiseOf('1,234.56'), 123456);
      expect(paiseOf('1 234'), 123400);
    });

    test('extra decimal digits round, and 1.239 stays a thousands group', () {
      expect(paiseOf('1.2399'), 124);
      // parseMoneyToMinorUnits's documented ambiguity: a three-digit tail
      // after one point is grouping. The keypad never builds it.
      expect(paiseOf('1.239'), 123900);
    });

    test('surrounding spaces are ignored', () {
      expect(paiseOf('  45  '), 4500);
      expect(paiseOf(' 120 + 45 '), 16500);
    });
  });

  group('arithmetic', () {
    test('addition and subtraction', () {
      expect(paiseOf('120+45'), 16500);
      expect(paiseOf('120−45'), 7500);
      expect(paiseOf('120-45'), 7500);
      expect(paiseOf('100+0.50+0.25'), 10075);
      expect(paiseOf('0.1+0.2'), 30); // no double drift
    });

    test('multiplication and division', () {
      expect(paiseOf('12.50×3'), 3750);
      expect(paiseOf('3×12.50'), 3750);
      expect(paiseOf('12.5*4'), 5000);
      expect(paiseOf('850÷4'), 21250);
      expect(paiseOf('850/4'), 21250);
      expect(paiseOf('10÷4'), 250);
    });

    test('× and ÷ bind tighter than + and −', () {
      expect(paiseOf('2+3×4'), 1400);
      expect(paiseOf('2×3+4'), 1000);
      expect(paiseOf('20−6÷2'), 1700);
      expect(paiseOf('10+20÷4−1'), 1400);
      expect(paiseOf('2+3×4−6÷2'), 1100);
    });

    test('equal ranks run left to right', () {
      expect(paiseOf('100−30−20'), 5000);
      expect(paiseOf('100−30+20'), 9000);
      expect(paiseOf('8÷2×4'), 1600);
      expect(paiseOf('8×2÷4'), 400);
      expect(paiseOf('100÷10÷2'), 500);
    });

    test('a step may go negative if the answer does not', () {
      expect(paiseOf('5−10+20'), 1500);
    });

    test('the large and the small', () {
      expect(paiseOf('250000×4'), 100000000);
    });
  });

  group('rounding', () {
    test('division rounds half up to the paise', () {
      expect(paiseOf('100÷3'), 3333); // 33.333.. down
      expect(paiseOf('200÷3'), 6667); // 66.666.. up
      expect(paiseOf('1÷8'), 13); // 0.125 -> 12.5 paise -> 13
      expect(paiseOf('1÷16'), 6); // 6.25 paise down
      expect(paiseOf('0.03÷2'), 2); // 1.5 paise up
    });

    test('multiplication rounds half up to the paise', () {
      expect(paiseOf('0.15×0.5'), 8); // 7.5 paise up
      expect(paiseOf('0.05×0.5'), 3); // 2.5 paise up
      expect(paiseOf('0.01×0.01'), null); // 0.01 paise rounds to nothing
    });

    test('rounds once, on the final answer', () {
      expect(paiseOf('100÷3×3'), 10000); // not 99.99
      expect(paiseOf('10÷3+10÷3+10÷3'), 1000);
      expect(paiseOf('1÷3+1÷3'), 67); // 66.67
    });
  });

  group('rejects', () {
    test('empty', () {
      expect(errorOf(''), AmountError.empty);
      expect(errorOf('   '), AmountError.empty);
    });

    test('a trailing operator', () {
      for (final input in ['120+', '120−', '120×', '120÷', '5+3×']) {
        expect(errorOf(input), AmountError.incomplete, reason: input);
      }
    });

    test('a leading or doubled operator, and things that are not numbers', () {
      for (final input in ['+5', '−5', '×5', '5++3', '5×÷3', '+', '.', '5+.']) {
        expect(errorOf(input), AmountError.invalid, reason: input);
      }
      expect(errorOf('12abc'), AmountError.invalid);
    });

    test('divide by zero', () {
      expect(errorOf('5÷0'), AmountError.divideByZero);
      expect(errorOf('5÷0.00'), AmountError.divideByZero);
      expect(errorOf('1+5÷0'), AmountError.divideByZero);
      expect(errorOf('0÷0'), AmountError.divideByZero);
      // A zero numerator is fine to divide, it just is not an amount.
      expect(errorOf('0÷5'), AmountError.notPositive);
    });

    test('zero or negative results', () {
      expect(errorOf('0'), AmountError.notPositive);
      expect(errorOf('0.00'), AmountError.notPositive);
      expect(errorOf('5−5'), AmountError.notPositive);
      expect(errorOf('5−10'), AmountError.notPositive);
      expect(errorOf('1×0'), AmountError.notPositive);
    });

    test('overflow beyond the cap', () {
      expect(paiseOf('999999999999.99'), maxAmountPaise);
      expect(errorOf('1000000000000'), AmountError.tooLarge);
      expect(errorOf('999999999999.99+0.01'), AmountError.tooLarge);
      expect(errorOf('999999999999×1000'), AmountError.tooLarge);
      // Long enough to wrap a plain int when multiplied by 100.
      expect(errorOf('92233720368547758'), AmountError.tooLarge);
      expect(errorOf('99999999999999999999999'), AmountError.tooLarge);
    });

    test('text far longer than the keypad allows', () {
      expect(errorOf('1+' * 60), AmountError.invalid);
    });
  });

  group('isAmountExpression', () {
    test('is true only when an operator is present', () {
      expect(isAmountExpression('120+45'), isTrue);
      expect(isAmountExpression('120×'), isTrue);
      expect(isAmountExpression('120'), isFalse);
      expect(isAmountExpression('12.5'), isFalse);
      expect(isAmountExpression(''), isFalse);
    });
  });

  group('formatPaiseAsInput', () {
    test('writes the plain text an amount field reads back', () {
      expect(formatPaiseAsInput(48000), '480');
      expect(formatPaiseAsInput(1250), '12.5');
      expect(formatPaiseAsInput(1234), '12.34');
      expect(formatPaiseAsInput(5), '0.05');
      expect(formatPaiseAsInput(100), '1');
      expect(formatPaiseAsInput(99999999999999), '999999999999.99');
    });

    test('round-trips through the evaluator', () {
      for (final paise in [
        1,
        5,
        10,
        99,
        100,
        101,
        1250,
        123456,
        maxAmountPaise,
      ]) {
        expect(paiseOf(formatPaiseAsInput(paise)), paise);
      }
    });
  });

  group('settleAmountText', () {
    test('works a sum out to one number', () {
      expect(settleAmountText('120+45'), '165');
      expect(settleAmountText('100÷3'), '33.33');
      expect(settleAmountText('480'), '480');
    });

    test('is null for anything that is not an amount', () {
      expect(settleAmountText('120+'), isNull);
      expect(settleAmountText('5÷0'), isNull);
      expect(settleAmountText(''), isNull);
    });
  });

  group('applyAmountKey', () {
    String press(String keys, [String start = '']) {
      var text = start;
      for (final key in keys.split('')) {
        text = applyAmountKey(text, key == '<' ? amountBackspace : key);
      }
      return text;
    }

    test('digits build a number', () {
      expect(press('1205'), '1205');
    });

    test('the 00 key adds two zeros, capped like zero presses', () {
      String doubleZero(String text) => applyAmountKey(text, amountDoubleZero);
      expect(doubleZero('5'), '500');
      expect(doubleZero('12.5'), '12.50'); // only one decimal place was free
      expect(doubleZero(''), '0');
      expect(doubleZero('0'), '0');
      expect(doubleZero('5+3'), '5+300');
      expect(doubleZero('99999999999'), '999999999990'); // 12-digit cap
    });

    test('a lone zero is replaced, not extended', () {
      expect(press('05'), '5');
      expect(press('000'), '0');
      expect(press('0.05'), '0.05');
      expect(press('5+07'), '5+7');
      expect(press('100'), '100');
    });

    test(
      'a point starts "0." on an empty number and works once per number',
      () {
        expect(press('.'), '0.');
        expect(press('.5'), '0.5');
        expect(press('1..5'), '1.5');
        expect(press('1.5.2'), '1.52'); // the second point is ignored
        expect(press('1.5+.5'), '1.5+0.5');
        expect(press('1.5+2.5'), '1.5+2.5');
      },
    );

    test('at most two decimal digits per number', () {
      expect(press('1.2345'), '1.23');
      expect(press('1.23+4.567'), '1.23+4.56');
    });

    test('at most twelve whole digits per number', () {
      expect(press('1234567890123'), '123456789012');
      expect(press('123456789012+9876543210987'), '123456789012+987654321098');
    });

    test('operators need a number before them', () {
      expect(press('+'), '');
      expect(press('×5'), '5');
      expect(press('5+'), '5+');
    });

    test('an operator after an operator replaces it', () {
      expect(press('5+×'), '5×');
      expect(press('5+−÷'), '5÷');
    });

    test('an operator after a bare point drops the point', () {
      expect(press('5.+'), '5+');
    });

    test('backspace removes one character and is safe on empty', () {
      expect(press('120+45<'), '120+4');
      expect(press('12<<<'), '');
      expect(press('<'), '');
      expect(press('1.<'), '1');
    });

    test('stops growing at the length limit but still backspaces', () {
      final long = '1+' * 20; // 40 chars
      expect(applyAmountKey(long, '5'), long);
      expect(applyAmountKey(long, '+'), long);
      expect(applyAmountKey(long, amountBackspace), long.substring(0, 39));
    });

    test(
      'whatever the keypad builds, the evaluator accepts it or says why',
      () {
        const sequences = ['120+45', '8÷4×3−1', '.5+.5', '12.5×4', '1000−1'];
        for (final keys in sequences) {
          final text = press(keys);
          expect(
            evaluateAmountExpression(text).isOk,
            isTrue,
            reason: '$keys -> $text',
          );
        }
      },
    );
  });
}
