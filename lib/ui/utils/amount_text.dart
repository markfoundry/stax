import 'package:flutter/services.dart';

import 'currency.dart';
import 'formatters.dart';

/// The Add screen's amount text as the user reads it: every number grouped
/// for the currency ("1,23,456.5+7,500"). The pad and the evaluator work on
/// the plain form, see [ungroupAmountText], so a comma in the field is only
/// ever a grouping mark.
///
/// Only the whole-number part of each number is grouped; a trailing point
/// and the decimals stay as typed. Operators and anything else pass through.
String groupAmountText(String text, CurrencyGrouping grouping) {
  final plain = ungroupAmountText(text);
  final out = StringBuffer();
  final number = StringBuffer();

  void flush() {
    if (number.isEmpty) return;
    final operand = number.toString();
    final point = operand.indexOf('.');
    final whole = point < 0 ? operand : operand.substring(0, point);
    final rest = point < 0 ? '' : operand.substring(point);
    out
      ..write(groupDigits(whole, grouping))
      ..write(rest);
    number.clear();
  }

  for (var i = 0; i < plain.length; i++) {
    final ch = plain[i];
    if (_isNumberChar(ch)) {
      number.write(ch);
    } else {
      flush();
      out.write(ch);
    }
  }
  flush();
  return out.toString();
}

/// [text] without grouping marks: what [applyAmountKey] and the evaluator read.
String ungroupAmountText(String text) => text.replaceAll(',', '');

bool _isNumberChar(String ch) =>
    ch == '.' || (ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39);

/// Regroups the amount field after every edit, keeping the caret beside the
/// same digit. A comma typed on a hardware keyboard is dropped, since the
/// grouping is automatic.
class AmountGroupingFormatter extends TextInputFormatter {
  const AmountGroupingFormatter(this.grouping);

  final CurrencyGrouping grouping;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final grouped = groupAmountText(newValue.text, grouping);
    if (grouped == newValue.text) return newValue;

    // Keep the caret after the same number of non-comma characters.
    final caret = newValue.selection.extentOffset.clamp(
      0,
      newValue.text.length,
    );
    final before = ungroupAmountText(newValue.text.substring(0, caret)).length;
    var offset = 0;
    var seen = 0;
    while (offset < grouped.length && seen < before) {
      if (grouped[offset] != ',') seen++;
      offset++;
    }
    return TextEditingValue(
      text: grouped,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
