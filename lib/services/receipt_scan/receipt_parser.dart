import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'parsed_receipt.dart';

/// Parses OCR'd receipt text or shared payment text into a [ParsedReceipt].
/// Pure text in, best-effort data out - no I/O, no DB access, so every
/// heuristic here is unit-testable on its own (see receipt_parser_test.dart).
ParsedReceipt parseReceipt(
  String rawText, {
  required TransactionSource source,
  String? receiptPath,
}) {
  final amount = _extractAmount(rawText);
  final payee = _extractPayee(rawText);
  return ParsedReceipt(
    amountPaise: amount == null ? null : (amount.amount * 100).round(),
    currencyCode: amount?.currencyCode,
    occurredAt: _extractOccurredAt(rawText),
    payee: payee,
    type: _looksLikeIncome(rawText)
        ? TransactionType.income
        : TransactionType.expense,
    categoryGuess: _guessCategoryKeyword('$payee $rawText'),
    source: source,
    receiptPath: receiptPath,
  );
}

/// Matches [categoryGuess] against [categories]' names using the same
/// substring convention as [categoryVisual] (e.g. `'food'` matches "Food &
/// Dining") - null if nothing matches, which just leaves category selection
/// to the Add screen's own default.
int? resolveCategoryId(String? categoryGuess, List<Category> categories) {
  if (categoryGuess == null) return null;
  for (final category in categories) {
    if (category.name.toLowerCase().contains(categoryGuess)) return category.id;
  }
  return null;
}

// --- Amount -----------------------------------------------------------

class _AmountMatch {
  final double amount;
  final String? currencyCode;
  _AmountMatch(this.amount, this.currencyCode);
}

// Matches both western (1,234,567) and Indian (1,23,45,67) digit grouping -
// the repeated group only needs 2-3 digits, not exactly 3. Every repeat is
// bounded so no start position can scan far: shared text is untrusted, and an
// unbounded repeat retried from each of n start positions is O(n^2).
const _numberPattern =
    r'(?:\d{1,3}(?:,\d{2,3}){1,4}(?:\.\d{1,2})?|\d{1,12}(?:\.\d{1,2})?)';
const _currencyMarker = r'(₹|Rs\.?|INR|\$|USD|€|EUR|£|GBP)';

final _leadingCurrency = RegExp(
  '$_currencyMarker\\s?($_numberPattern)',
  caseSensitive: false,
);
// The (?:^|\D) guard stops a match starting mid-number, which is what made
// this quadratic on a long digit run.
final _trailingCurrency = RegExp(
  '(?:^|\\D)($_numberPattern)\\s?$_currencyMarker\\b',
  caseSensitive: false,
);
final _bareNumber = RegExp(_numberPattern);

_AmountMatch? _extractAmount(String text) {
  final lines = text.split('\n');

  for (final line in lines) {
    if (line.toLowerCase().contains('grand total')) {
      final match = _matchAmountInLine(line);
      if (match != null) return match;
    }
  }
  for (final line in lines) {
    final lower = line.toLowerCase();
    if (lower.contains('total') && !lower.contains('subtotal')) {
      final match = _matchAmountInLine(line);
      if (match != null) return match;
    }
  }
  for (final line in lines) {
    final lower = line.toLowerCase();
    if (lower.contains('amount') ||
        lower.contains('paid') ||
        lower.contains('amt')) {
      final match = _matchAmountInLine(line);
      if (match != null) return match;
    }
  }

  final anywhere = _matchAmountInLine(text);
  if (anywhere != null) return anywhere;

  // No currency marker anywhere (e.g. OCR dropped the ₹ glyph) - first strip
  // the things most often mistaken for the amount in a payment screenshot:
  // masked account/card numbers (XXXX3847), clock times (04:48), ordinal and
  // apostrophe-year date bits (10th, '26), and long transaction ids. Then
  // take the largest plausible bare number that survives.
  final denoised = text
      .replaceAllMapped(
        // Consumes every mask run whole (digits or not) so a run that isn't
        // followed by digits is never retried from each of its characters.
        RegExp(r'[X*x]{2,}(\s*\d+)?'),
        (m) => m.group(1) == null ? m.group(0)! : ' ',
      )
      .replaceAll(RegExp(r'\b\d{1,2}:\d{2}\b'), ' ')
      .replaceAll(
        RegExp(r'\b\d{1,2}(?:st|nd|rd|th)\b', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r"['’]\d{2}\b"), ' ')
      .replaceAll(RegExp(r'\b\d{7,}\b'), ' ');
  double? best;
  for (final match in _bareNumber.allMatches(denoised)) {
    final raw = match.group(0)!;
    final looksFormatted = raw.contains(',') || raw.contains('.');
    final digitsOnly = raw.replaceAll(RegExp(r'[.,]'), '');
    final looksLikeYear =
        digitsOnly.length == 4 &&
        int.parse(digitsOnly) >= 1900 &&
        int.parse(digitsOnly) <= 2099;
    if (!looksFormatted && (digitsOnly.length > 6 || looksLikeYear)) continue;
    final value = _parseNumber(raw);
    if (best == null || value > best) best = value;
  }
  return best == null ? null : _AmountMatch(best, null);
}

_AmountMatch? _matchAmountInLine(String line) {
  final leading = _leadingCurrency.firstMatch(line);
  if (leading != null) {
    return _AmountMatch(
      _parseNumber(leading.group(2)!),
      _currencyCodeFor(leading.group(1)!),
    );
  }
  final trailing = _trailingCurrency.firstMatch(line);
  if (trailing != null) {
    return _AmountMatch(
      _parseNumber(trailing.group(1)!),
      _currencyCodeFor(trailing.group(2)!),
    );
  }
  return null;
}

double _parseNumber(String raw) => double.parse(raw.replaceAll(',', ''));

String? _currencyCodeFor(String marker) {
  final lower = marker.toLowerCase();
  if (lower.contains('₹') || lower.contains('rs') || lower.contains('inr')) {
    return 'INR';
  }
  if (lower.contains(r'$') || lower.contains('usd')) return 'USD';
  if (lower.contains('€') || lower.contains('eur')) return 'EUR';
  if (lower.contains('£') || lower.contains('gbp')) return 'GBP';
  return null;
}

// --- Date & time --------------------------------------------------------

const _monthAbbrev = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

// Accepts an optional ordinal ("10th") and an apostrophe/short year ("jul'26"
// or "jul 26") as well as the plain "10 July 2026" form.
final _monthNameDate = RegExp(
  r"\b(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]{3,})[\s'’]*(\d{2,4})\b",
  caseSensitive: false,
);
final _numericDate = RegExp(r'\b(\d{1,2})[/\-](\d{1,2})[/\-](\d{2,4})\b');
final _amPmTime = RegExp(r'\b(\d{1,2}):(\d{2})\s?([AaPp][Mm])\b');
final _bareTime = RegExp(r'\b([01]?\d|2[0-3]):([0-5]\d)\b');

/// Combines whatever date and/or time pattern is found into one [DateTime].
/// A date with no time defaults to noon; a time with no date defaults to
/// today. Null only when neither was found at all.
DateTime? _extractOccurredAt(String text) {
  int? year, month, day;

  // Iterate matches (not just the first): the looser pattern can match
  // non-dates like "80 SUCCESSFUL 04" whose "month" isn't real - skip those
  // and keep looking for one that resolves to an actual month.
  for (final monthNameMatch in _monthNameDate.allMatches(text)) {
    final month3 = monthNameMatch.group(2)!.toLowerCase().substring(0, 3);
    final resolvedMonth = _monthAbbrev[month3];
    if (resolvedMonth == null) continue;
    day = int.parse(monthNameMatch.group(1)!);
    month = resolvedMonth;
    var parsedYear = int.parse(monthNameMatch.group(3)!);
    if (parsedYear < 100) parsedYear += 2000;
    year = parsedYear;
    break;
  }
  if (year == null) {
    final numericMatch = _numericDate.firstMatch(text);
    if (numericMatch != null) {
      day = int.parse(numericMatch.group(1)!);
      month = int.parse(numericMatch.group(2)!);
      var parsedYear = int.parse(numericMatch.group(3)!);
      if (parsedYear < 100) parsedYear += 2000;
      year = parsedYear;
    }
  }

  int hour = 12, minute = 0;
  final amPmMatch = _amPmTime.firstMatch(text);
  final bareTimeMatch = _bareTime.firstMatch(text);
  if (amPmMatch != null) {
    hour = int.parse(amPmMatch.group(1)!) % 12;
    minute = int.parse(amPmMatch.group(2)!);
    if (amPmMatch.group(3)!.toLowerCase() == 'pm') hour += 12;
  } else if (bareTimeMatch != null) {
    hour = int.parse(bareTimeMatch.group(1)!);
    minute = int.parse(bareTimeMatch.group(2)!);
  }

  if (year == null && amPmMatch == null && bareTimeMatch == null) return null;
  final now = DateTime.now();
  return DateTime(
    year ?? now.year,
    month ?? now.month,
    day ?? now.day,
    hour,
    minute,
  );
}

// --- Payee ---------------------------------------------------------------

final _payeePatterns = [
  // UPI/payment-app phrasing, e.g. CRED's "send money to <merchant>
  // instantly" footer - a specific, reliable signal, so it wins over the
  // generic "from ..." pattern below (which would otherwise grab "from your
  // BANK OF INDIA account").
  RegExp(
    r'\bsend money to\s+([^\n]{1,100}?)\s+instantly',
    caseSensitive: false,
  ),
  // Explicit destination phrasing ("paid to Swiggy"). The \n alternative is
  // required: bare $ anchors end-of-*string*, not end-of-line, and [^\n]
  // can never consume the newline itself to reach it.
  RegExp(
    r'\b(?:paid to|sent to|transferred to)\b\s+([^\n]+?)(?:\s+(?:using|via|on|UPI)\b|\n|$)',
    caseSensitive: false,
  ),
  // "from <name>" for received-money phrasing - excluded when it's actually
  // a bank-SMS source account ("debited from A/c ..."), not a payee at all.
  RegExp(
    r'\bfrom\s+(?!(?:a\/?c\b|acc(?:ount)?\b))([^\n]+?)(?:\s+(?:using|via|on|UPI)\b|\n|$)',
    caseSensitive: false,
  ),
  // Bank-SMS destination VPA ("to VPA merchant@bank").
  RegExp(
    r'\bto\s+VPA\s+([^\n]+?)(?:\s+(?:using|via|on)\b|\n|$)',
    caseSensitive: false,
  ),
  RegExp(
    r'(?:^|\n)[^\S\n]*(?:bill to|paid to|merchant|payee)\s*[:\-]\s*([^\n]+)',
    caseSensitive: false,
  ),
];

/// Tries each labeled/phrased pattern above in order, then falls back to
/// the first non-blank line (common for OCR receipts, where the top line
/// is the business name) unless that line looks like a pure amount.
String? _extractPayee(String text) {
  for (final pattern in _payeePatterns) {
    final match = pattern.firstMatch(text);
    final value = match?.group(1)?.trim();
    if (value != null && value.isNotEmpty) return _cleanPayee(value);
  }

  final firstLine = text
      .split('\n')
      .map((line) => line.trim())
      .firstWhere((line) => line.length >= 3, orElse: () => '');
  if (firstLine.isEmpty || firstLine.length > 40) return null;
  final isPureAmountLine =
      _bareNumber.hasMatch(firstLine) &&
      firstLine.replaceAll(RegExp(r'[\d\s.,₹$]'), '').isEmpty;
  return isPureAmountLine ? null : _cleanPayee(firstLine);
}

String _cleanPayee(String value) {
  var cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Manual trim: `[.,;:-]+$` retried from every punctuation char is O(n^2).
  var end = cleaned.length;
  while (end > 0 && '.,;:-'.contains(cleaned[end - 1])) {
    end--;
  }
  cleaned = cleaned.substring(0, end).trim();
  return cleaned.length > 60 ? cleaned.substring(0, 60).trim() : cleaned;
}

// --- Category + type guess ------------------------------------------------

/// Merchant/word -> category keyword, resolved to a real category by
/// [resolveCategoryId]. Keys are lowercase substrings matched against the
/// payee and full text; values mirror category_visuals.dart's own keyword
/// convention so a hit here always matches a real seeded category name.
const _merchantCategoryHints = <String, String>{
  'swiggy': 'food',
  'zomato': 'food',
  'dominos': 'food',
  'pizza': 'food',
  'mcdonald': 'food',
  'kfc': 'food',
  'starbucks': 'food',
  'cafe': 'food',
  'restaurant': 'food',
  'dining': 'food',
  'eatery': 'food',
  'burger': 'food',
  'uber': 'transport',
  'ola': 'transport',
  'rapido': 'transport',
  'metro': 'transport',
  'petrol': 'transport',
  'fuel': 'transport',
  'parking': 'transport',
  'irctc': 'transport',
  'railway': 'transport',
  'taxi': 'transport',
  'cab': 'transport',
  'amazon': 'shop',
  'myntra': 'shop',
  'flipkart': 'shop',
  'ajio': 'shop',
  'mall': 'shop',
  'nykaa': 'shop',
  'bigbasket': 'grocer',
  'grofers': 'grocer',
  'blinkit': 'grocer',
  'zepto': 'grocer',
  'dmart': 'grocer',
  'grocery': 'grocer',
  'groceries': 'grocer',
  'supermarket': 'grocer',
  'electricity': 'bill',
  'broadband': 'bill',
  'airtel': 'bill',
  'jio': 'bill',
  'vodafone': 'bill',
  'recharge': 'bill',
  'wifi': 'bill',
  'rent': 'bill',
  'dth': 'bill',
  'pharmacy': 'health',
  'hospital': 'health',
  'clinic': 'health',
  'apollo': 'health',
  'medical': 'health',
  'medicine': 'health',
  'doctor': 'health',
  'diagnostic': 'health',
  'netflix': 'entertain',
  'spotify': 'entertain',
  'hotstar': 'entertain',
  'pvr': 'entertain',
  'inox': 'entertain',
  'cinema': 'entertain',
  'movie': 'entertain',
  'bookmyshow': 'entertain',
};

/// Public entry to the merchant -> category keyword hints, shared with
/// SMS capture. Pass the result to [resolveCategoryId].
String? merchantCategoryHint(String text) => _guessCategoryKeyword(text);

String? _guessCategoryKeyword(String text) {
  final lower = text.toLowerCase();
  for (final entry in _merchantCategoryHints.entries) {
    if (lower.contains(entry.key)) return entry.value;
  }
  return null;
}

final _incomeHints = RegExp(
  r'\b(received|credited|refund|refunded|cashback|deposited)\b',
  caseSensitive: false,
);

bool _looksLikeIncome(String text) => _incomeHints.hasMatch(text);
