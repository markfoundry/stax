/// The Add screen's amount sums ("120+45", "850÷4") and the keypad rules that
/// build them.
///
/// Money stays in integer paise end to end. Operands go through
/// [parseMoneyToMinorUnits], so a lone number reads exactly as it always did,
/// and the arithmetic runs on exact fractions (BigInt), rounding half up to
/// the paise once, on the final result. That keeps `100÷3×3` at 100.00
/// instead of 99.99, and means no double ever touches an amount.
library;

import 'money_parse.dart';

/// Largest amount an entry may hold: 999,999,999,999.99 in major units. The
/// app had no cap before; this keeps every sum of stored rows well inside a
/// 64-bit integer and stops `parseMoneyToMinorUnits`'s `x * 100` from
/// wrapping on absurd input.
const maxAmountPaise = 99999999999999;

/// Operator characters the keypad writes (U+2212 minus, U+00D7, U+00F7).
const amountPlus = '+';
const amountMinus = '−';
const amountTimes = '×';
const amountDivide = '÷';

/// Key id for backspace in [applyAmountKey]. Every other key is the
/// character it types: a digit, `.` or one of the four operators.
const amountBackspace = 'backspace';

/// Key id for the basic numpad's "00" key: two zeros, each placed (and
/// capped) like a "0" key press.
const amountDoubleZero = '00';

/// Longest text the keypad lets you build.
const amountMaxLength = 40;

/// Most whole-number digits one number may have (999,999,999,999).
const amountMaxIntegerDigits = 12;

/// Why a sum could not become an amount.
enum AmountError {
  /// Nothing typed.
  empty,

  /// Ends on an operator ("120+").
  incomplete,

  /// Malformed: a leading or doubled operator, or a number that is not one.
  invalid,

  /// A division by zero somewhere in the sum.
  divideByZero,

  /// Zero, negative, or rounds to less than one paise.
  notPositive,

  /// Beyond [maxAmountPaise].
  tooLarge,
}

/// Either [paise] (a positive amount) or the [error] that stopped it.
class AmountResult {
  final int? paise;
  final AmountError? error;

  const AmountResult.ok(int this.paise) : error = null;
  const AmountResult.failure(AmountError this.error) : paise = null;

  bool get isOk => paise != null;

  @override
  String toString() =>
      isOk ? 'AmountResult.ok($paise)' : 'AmountResult($error)';
}

/// What the Add screen tells the user for each [AmountError].
String amountErrorMessage(AmountError error) => switch (error) {
  AmountError.empty || AmountError.invalid => 'Enter a valid amount',
  AmountError.incomplete => 'Finish the sum or remove the last sign',
  AmountError.divideByZero => "Can't divide by zero",
  AmountError.notPositive => 'Amount must be more than zero',
  AmountError.tooLarge => 'That amount is too large',
};

const _operatorChars = '+-−–×÷*/';

bool _isOperator(String ch) => ch.length == 1 && _operatorChars.contains(ch);

/// True when [text] holds an operator, i.e. it is a sum and not one number.
bool isAmountExpression(String text) => text.split('').any(_isOperator);

final _operandChars = RegExp(r'^[0-9.,\s]+$');

/// Evaluates [input]: one number, or a sum with `+ − × ÷` (ASCII `- * /`
/// work too). `×` and `÷` bind tighter than `+` and `−`; equal ranks go left
/// to right. A decimal point or comma is read the way
/// [parseMoneyToMinorUnits] reads it, so a single number is unchanged.
///
/// The result must be a whole number of paise above zero and no more than
/// [maxAmountPaise]; the only rounding is half up on the final answer. An
/// intermediate step may go negative ("5-10+20" is 15).
AmountResult evaluateAmountExpression(String input) {
  final text = input.trim();
  if (text.isEmpty) return const AmountResult.failure(AmountError.empty);
  if (text.length > 100) return const AmountResult.failure(AmountError.invalid);

  final operands = <String>[];
  final operators = <String>[];
  final current = StringBuffer();
  for (final ch in text.split('')) {
    if (_isOperator(ch)) {
      operands.add(current.toString().trim());
      current.clear();
      operators.add(_canonicalOperator(ch));
    } else {
      current.write(ch);
    }
  }
  operands.add(current.toString().trim());

  // A leading or doubled operator leaves an empty slot before the last one.
  for (var i = 0; i < operands.length - 1; i++) {
    if (operands[i].isEmpty) {
      return const AmountResult.failure(AmountError.invalid);
    }
  }
  if (operands.last.isEmpty) {
    return const AmountResult.failure(AmountError.incomplete);
  }

  final values = <int>[];
  for (final operand in operands) {
    if (!_operandChars.hasMatch(operand)) {
      return const AmountResult.failure(AmountError.invalid);
    }
    // parseMoneyToMinorUnits multiplies by 100 in a plain int; a number this
    // long could wrap before the cap below ever sees it.
    final digits = operand.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digits > 15) return const AmountResult.failure(AmountError.tooLarge);
    final paise = parseMoneyToMinorUnits(operand);
    if (paise == null) return const AmountResult.failure(AmountError.invalid);
    values.add(paise);
  }

  // Sum of terms; each term is a left-to-right chain of × and ÷.
  var total = _Fraction.zero;
  var termIsNegative = false;
  var term = _Fraction.of(values.first);
  for (var i = 0; i < operators.length; i++) {
    final next = values[i + 1];
    switch (operators[i]) {
      case amountTimes:
        term = term.times(next);
      case amountDivide:
        if (next == 0) {
          return const AmountResult.failure(AmountError.divideByZero);
        }
        term = term.dividedBy(next);
      default:
        total = termIsNegative ? total - term : total + term;
        termIsNegative = operators[i] == amountMinus;
        term = _Fraction.of(next);
    }
  }
  total = termIsNegative ? total - term : total + term;

  if (!total.isPositive) {
    return const AmountResult.failure(AmountError.notPositive);
  }
  final rounded = total.roundHalfUp();
  if (rounded == BigInt.zero) {
    return const AmountResult.failure(AmountError.notPositive);
  }
  if (rounded > BigInt.from(maxAmountPaise)) {
    return const AmountResult.failure(AmountError.tooLarge);
  }
  return AmountResult.ok(rounded.toInt());
}

String _canonicalOperator(String ch) => switch (ch) {
  '+' => amountPlus,
  '-' || '−' || '–' => amountMinus,
  '*' || '×' => amountTimes,
  _ => amountDivide,
};

/// An exact number of paise as numerator / denominator (denominator > 0).
class _Fraction {
  final BigInt n;
  final BigInt d;

  const _Fraction._(this.n, this.d);

  static final zero = _Fraction._(BigInt.zero, BigInt.one);

  static _Fraction of(int paise) => _Fraction._(BigInt.from(paise), BigInt.one);

  static _Fraction _reduced(BigInt n, BigInt d) {
    final g = n.gcd(d);
    return g == BigInt.zero || g == BigInt.one
        ? _Fraction._(n, d)
        : _Fraction._(n ~/ g, d ~/ g);
  }

  _Fraction operator +(_Fraction o) => _reduced(n * o.d + o.n * d, d * o.d);
  _Fraction operator -(_Fraction o) => _reduced(n * o.d - o.n * d, d * o.d);

  /// This many paise times a plain number written as [paise] hundredths.
  _Fraction times(int paise) =>
      _reduced(n * BigInt.from(paise), d * BigInt.from(100));

  /// This many paise divided by a plain number written as [paise] hundredths
  /// (never zero: the caller checks).
  _Fraction dividedBy(int paise) =>
      _reduced(n * BigInt.from(100), d * BigInt.from(paise));

  bool get isPositive => n > BigInt.zero;

  /// Positive values only.
  BigInt roundHalfUp() => (n * BigInt.two + d) ~/ (d * BigInt.two);
}

/// Plain text for [paise] that an amount field reads back unchanged:
/// 48000 -> "480", 1250 -> "12.5", 5 -> "0.05". Integer maths only, so it is
/// exact at any size.
String formatPaiseAsInput(int paise) {
  final whole = paise ~/ 100;
  final fraction = paise % 100;
  if (fraction == 0) return '$whole';
  final digits = fraction.toString().padLeft(2, '0');
  final trimmed = digits.endsWith('0')
      ? digits.substring(0, digits.length - 1)
      : digits;
  return '$whole.$trimmed';
}

/// The text with [key] applied, the way the Add screen's keypad edits it.
/// [key] is a digit, `.`, [amountDoubleZero], one of the four operators or
/// [amountBackspace].
///
/// Returns [text] unchanged when the key does nothing: an operator on an
/// empty field, a third decimal digit, a second `.` in one number, a number
/// past [amountMaxIntegerDigits] or text past [amountMaxLength]. An operator
/// right after another replaces it, and one right after a lone `.` drops the
/// dot, so a slip never leaves a malformed sum behind.
String applyAmountKey(String text, String key) {
  if (key == amountDoubleZero) {
    return applyAmountKey(applyAmountKey(text, '0'), '0');
  }
  if (key == amountBackspace) {
    return text.isEmpty ? text : text.substring(0, text.length - 1);
  }
  final last = text.isEmpty ? '' : text[text.length - 1];
  final head = text.isEmpty ? '' : text.substring(0, text.length - 1);

  if (_isOperator(key)) {
    if (text.isEmpty) return text;
    if (_isOperator(last) || last == '.') return '$head$key';
    return text.length >= amountMaxLength ? text : '$text$key';
  }
  if (text.length >= amountMaxLength) return text;

  final operand = _currentOperand(text);
  if (key == '.') {
    if (operand.contains('.') || operand.contains(',')) return text;
    return operand.isEmpty ? '${text}0.' : '$text.';
  }

  // A digit. A lone "0" is replaced rather than extended ("05" -> "5").
  if (operand == '0') return '$head$key';
  final dot = operand.indexOf(RegExp(r'[.,]'));
  if (dot >= 0) {
    if (operand.length - dot - 1 >= 2) return text;
  } else if (operand.length >= amountMaxIntegerDigits) {
    return text;
  }
  return '$text$key';
}

/// The number being typed: everything after the last operator.
String _currentOperand(String text) {
  var start = text.length;
  while (start > 0 && !_isOperator(text[start - 1])) {
    start--;
  }
  return text.substring(start);
}

/// What the "=" key puts in the field: [text] worked out to one plain
/// number, or null when it is not a valid sum.
String? settleAmountText(String text) {
  final result = evaluateAmountExpression(text);
  final paise = result.paise;
  return paise == null ? null : formatPaiseAsInput(paise);
}
