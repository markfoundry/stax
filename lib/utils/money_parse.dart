/// Parsing user- and file-supplied money strings into paise.
///
/// Shared by CSV import and every amount field in the UI so the two can't
/// disagree about what "1,50" means. They used to: the CSV importer deleted
/// every non-`[0-9.]` character (turning the European "1.234,56" into
/// "1.23456", a ~1000x error) while the input fields stripped commas
/// keystroke-by-keystroke (turning a typed "1,50" into "150", a 100x
/// error). Both parsed cleanly and saved silently.
library;

/// Separators that can appear inside a number, in any locale we accept.
const _groupingAndDecimal = {',', '.', ' ', ' ', ' '};

/// Parses [input] as a non-negative money amount and returns it in minor
/// units (paise/cents), or null if it isn't a number.
///
/// Handles both major conventions, deciding which separator is the decimal
/// one from the string itself rather than from a locale setting:
///
/// * Both `.` and `,` present - whichever comes LAST is the decimal
///   separator, the other is grouping. `1.234,56` -> 123456,
///   `1,234.56` -> 123456.
/// * Only one present, more than once - it's grouping. `1.234.567` ->
///   123456700.
/// * Only one present, once - grouping if it's followed by exactly three
///   digits and preceded by at least one (`1,234` -> 123400), decimal
///   otherwise (`1,5` -> 150, `12,34` -> 1234).
///
/// The three-digit rule is the one genuinely ambiguous case: `1.234` is
/// 1234 in Europe and 1.234 in the US. Grouping wins because money is
/// conventionally written to two decimals, so a three-digit tail is far
/// more likely to be a thousands group than a sub-paise fraction.
///
/// Sign, currency symbols and whitespace are the caller's business - strip
/// them first. Returns null rather than throwing, so a bad CSV cell can be
/// reported as a row error instead of aborting the import.
int? parseMoneyToMinorUnits(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  // Keep digits and separators; drop currency symbols, letters, NBSPs used
  // as grouping, and anything else decorative.
  final buffer = StringBuffer();
  for (final rune in trimmed.split('')) {
    if (RegExp(r'[0-9]').hasMatch(rune)) {
      buffer.write(rune);
    } else if (_groupingAndDecimal.contains(rune)) {
      // Spaces are only ever grouping, never decimal - normalise them out.
      if (rune == ',' || rune == '.') buffer.write(rune);
    }
  }
  var s = buffer.toString();
  if (s.isEmpty) return null;

  final lastComma = s.lastIndexOf(',');
  final lastDot = s.lastIndexOf('.');

  int decimalAt;
  if (lastComma >= 0 && lastDot >= 0) {
    decimalAt = lastComma > lastDot ? lastComma : lastDot;
  } else if (lastComma >= 0 || lastDot >= 0) {
    final only = lastComma >= 0 ? lastComma : lastDot;
    final separator = s[only];
    final occurrences = separator == ','
        ? ','.allMatches(s)
        : '.'.allMatches(s);
    final tail = s.length - only - 1;
    // A grouping run never starts with a zero group, so "0.005" is a
    // fraction even though it has the three-digit tail that otherwise
    // signals thousands.
    final isGrouping =
        occurrences.length > 1 || (tail == 3 && only > 0 && !s.startsWith('0'));
    decimalAt = isGrouping ? -1 : only;
  } else {
    decimalAt = -1;
  }

  final String whole;
  final String fraction;
  if (decimalAt >= 0) {
    whole = s.substring(0, decimalAt).replaceAll(RegExp(r'[.,]'), '');
    fraction = s.substring(decimalAt + 1).replaceAll(RegExp(r'[.,]'), '');
  } else {
    whole = s.replaceAll(RegExp(r'[.,]'), '');
    fraction = '';
  }

  if (whole.isEmpty && fraction.isEmpty) return null;

  final wholeValue = whole.isEmpty ? 0 : int.tryParse(whole);
  if (wholeValue == null) return null;

  // Round to two decimal places rather than truncating, so 1.239 -> 124
  // paise instead of 123.
  final paddedFraction = fraction.padRight(3, '0').substring(0, 3);
  final fractionValue = int.tryParse(paddedFraction);
  if (fractionValue == null) return null;
  final minorFromFraction = (fractionValue / 10).round();

  return wholeValue * 100 + minorFromFraction;
}

/// Characters an amount `TextField` should accept.
///
/// Both separators are allowed through so a comma-decimal user can type
/// naturally; [parseMoneyToMinorUnits] works out which one they meant.
/// Filtering the comma out at the keystroke level - which is what the app
/// used to do - silently turned "1,50" into "150".
final amountInputPattern = RegExp(r'[0-9.,]');
