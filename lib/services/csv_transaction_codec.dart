import 'package:csv/csv.dart';

import '../data/local/enums.dart';
import '../utils/money_parse.dart';

/// The header Stax writes on export - also the first alias checked for each
/// column when reading one back in; see the `_...Aliases` sets below for
/// every other header name [parseTransactionsCsv] also accepts.
const csvColumnHeaders = [
  'date',
  'type',
  'amount',
  'category',
  'account',
  'payee',
  'note',
  'origin',
];

/// One transaction ready to encode to CSV, or decoded from CSV before
/// CsvImportService maps its category/account names to real ids.
class CsvTransactionRow {
  final DateTime occurredAt;
  final TransactionType type;
  final int amountPaise;
  final String categoryName;
  final String? accountName;
  final String? payee;
  final String? note;

  /// How the transaction was created. Files without an `origin` column
  /// (anything before v5, or other apps) read as manual.
  final TransactionSource source;

  const CsvTransactionRow({
    required this.occurredAt,
    required this.type,
    required this.amountPaise,
    required this.categoryName,
    this.accountName,
    this.payee,
    this.note,
    this.source = TransactionSource.manual,
  });
}

/// A data row that couldn't be turned into a [CsvTransactionRow], and why -
/// surfaced to the user in the import summary. [rowNumber] is 1-based and
/// counts the header as row 1, matching how a spreadsheet would number it;
/// it's 0 for an issue that isn't tied to a specific row.
class CsvRowIssue {
  final int rowNumber;
  final String reason;

  const CsvRowIssue({required this.rowNumber, required this.reason});
}

class CsvParseResult {
  final List<({int rowNumber, CsvTransactionRow row})> rows;
  final List<CsvRowIssue> issues;

  const CsvParseResult({required this.rows, required this.issues});
}

final _csvCodec = Csv();

/// Written at the front of an export so Excel reads it as UTF-8 instead of
/// the system ANSI codepage - without it, any non-ASCII payee or category
/// (emoji, accented or non-Latin names) opens as mojibake. Stripped again
/// on import; see [parseTransactionsCsv].
const _utf8Bom = '﻿';

/// Leading characters that make Excel, LibreOffice and Google Sheets treat
/// a cell as a formula rather than text.
const _formulaTriggers = {'=', '+', '-', '@', '\t', '\r'};

/// Prefixes a lone `'` to any free-text cell that would otherwise be
/// evaluated as a formula when the export is opened in a spreadsheet.
///
/// `payee` and `note` are unrestricted free text, and `payee` can also be
/// populated from text shared in by any other app, so a value like
/// `=HYPERLINK("http://evil","x")` would execute on open. Quoting the field
/// doesn't help - spreadsheets evaluate quoted formulas too - so the lone
/// apostrophe is the standard mitigation.
///
/// Applied only to the free-text columns, never to date/type/amount, so it
/// can't mangle a number. [_unescapeFormula] reverses it precisely (only
/// when a trigger character actually follows), keeping the round trip
/// lossless for a payee that genuinely begins with an apostrophe.
String _escapeFormula(String value) {
  if (value.isEmpty) return value;
  return _formulaTriggers.contains(value[0]) ? "'$value" : value;
}

String _unescapeFormula(String value) {
  if (value.length < 2 || value[0] != "'") return value;
  return _formulaTriggers.contains(value[1]) ? value.substring(1) : value;
}

/// Encodes [rows] with Stax's own header, most portable column order, and
/// currency-neutral amount (plain decimal rupees, no ₹ symbol or grouping).
String encodeTransactionsCsv(List<CsvTransactionRow> rows) {
  final table = <List<String>>[
    csvColumnHeaders,
    for (final row in rows)
      [
        row.occurredAt.toIso8601String(),
        row.type == TransactionType.expense ? 'expense' : 'income',
        (row.amountPaise / 100).toStringAsFixed(2),
        _escapeFormula(row.categoryName),
        _escapeFormula(row.accountName ?? ''),
        _escapeFormula(row.payee ?? ''),
        _escapeFormula(row.note ?? ''),
        row.source.name,
      ],
  ];
  return '$_utf8Bom${_csvCodec.encode(table)}';
}

/// Tolerantly parses a CSV export: accepts Stax's own header verbatim, plus
/// common variants from other expense trackers (flexible header aliases,
/// several date shapes, a signed amount standing in for a missing type
/// column, and currency symbols/commas in amounts). Never throws - anything
/// that can't be made sense of is reported as a [CsvRowIssue] instead.
CsvParseResult parseTransactionsCsv(String content) {
  // Our own exports lead with a UTF-8 BOM (see encodeTransactionsCsv), and
  // so do plenty of spreadsheet exports; left in place it would become part
  // of the first header name and stop that column resolving.
  final withoutBom = content.startsWith(_utf8Bom)
      ? content.substring(_utf8Bom.length)
      : content;
  if (withoutBom.trim().isEmpty) {
    return const CsvParseResult(rows: [], issues: []);
  }

  List<List<dynamic>> table;
  try {
    table = _csvCodec.decode(withoutBom);
  } catch (_) {
    return const CsvParseResult(
      rows: [],
      issues: [
        CsvRowIssue(rowNumber: 0, reason: 'file could not be read as csv'),
      ],
    );
  }
  if (table.isEmpty) return const CsvParseResult(rows: [], issues: []);

  final columns = _resolveColumns(table.first);
  final rows = <({int rowNumber, CsvTransactionRow row})>[];
  final issues = <CsvRowIssue>[];

  for (var i = 1; i < table.length; i++) {
    final raw = table[i];
    // skipEmptyLines (on by default) only catches genuinely blank lines - a
    // row of all-empty fields (e.g. ",,,,,,") still reaches here and should
    // be skipped quietly rather than reported as an error.
    if (raw.every((cell) => cell.toString().trim().isEmpty)) continue;

    final rowNumber = i + 1;
    final (row, issue) = _parseRow(raw, columns);
    if (row != null) {
      rows.add((rowNumber: rowNumber, row: row));
    } else {
      issues.add(CsvRowIssue(rowNumber: rowNumber, reason: issue!));
    }
  }

  return CsvParseResult(rows: rows, issues: issues);
}

class _Columns {
  final int? date;
  final int? type;
  final int? amount;
  final int? category;
  final int? account;
  final int? payee;
  final int? note;
  final int? origin;

  const _Columns({
    this.date,
    this.type,
    this.amount,
    this.category,
    this.account,
    this.payee,
    this.note,
    this.origin,
  });
}

const _dateAliases = {
  'date',
  'transactiondate',
  'txndate',
  'postingdate',
  'datetime',
  'time',
  'timestamp',
};
const _typeAliases = {
  'type',
  'transactiontype',
  'txntype',
  'direction',
  'flow',
  'debitcredit',
  'drcr',
};
const _amountAliases = {
  'amount',
  'amt',
  'value',
  'total',
  'sum',
  'price',
  'cost',
  'transactionamount',
};
const _categoryAliases = {'category', 'categoryname', 'cat', 'label', 'tag'};
const _accountAliases = {
  'account',
  'accountname',
  'wallet',
  'source',
  'paymentmethod',
  'paymentmode',
  'mode',
};
const _payeeAliases = {'payee', 'merchant', 'vendor', 'description', 'title'};
const _noteAliases = {
  'note',
  'notes',
  'memo',
  'comment',
  'comments',
  'remark',
  'remarks',
};

/// Lowercases and strips spaces/underscores/hyphens so "Category Name",
/// "category_name" and "categoryname" all match the same alias.
String _normalizeHeader(dynamic cell) =>
    cell.toString().trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

_Columns _resolveColumns(List<dynamic> header) {
  int? date, type, amount, category, account, payee, note, origin;
  for (var i = 0; i < header.length; i++) {
    final h = _normalizeHeader(header[i]);
    if (date == null && _dateAliases.contains(h)) {
      date = i;
    } else if (type == null && _typeAliases.contains(h)) {
      type = i;
    } else if (amount == null && _amountAliases.contains(h)) {
      amount = i;
    } else if (category == null && _categoryAliases.contains(h)) {
      category = i;
    } else if (account == null && _accountAliases.contains(h)) {
      account = i;
    } else if (payee == null && _payeeAliases.contains(h)) {
      payee = i;
    } else if (note == null && _noteAliases.contains(h)) {
      note = i;
    } else if (origin == null && h == 'origin') {
      origin = i;
    }
  }
  return _Columns(
    date: date,
    type: type,
    amount: amount,
    category: category,
    account: account,
    payee: payee,
    note: note,
    origin: origin,
  );
}

String _cell(List<dynamic> row, int? index) {
  if (index == null || index >= row.length) return '';
  return row[index].toString().trim();
}

String? _emptyToNull(String s) => s.isEmpty ? null : s;

final _sourcesByName = TransactionSource.values.asNameMap();

(CsvTransactionRow?, String?) _parseRow(List<dynamic> raw, _Columns columns) {
  final (amount, amountProblem) = _parseAmount(_cell(raw, columns.amount));
  if (amount == null) return (null, amountProblem);

  final occurredAt = _parseDate(_cell(raw, columns.date));
  if (occurredAt == null) return (null, 'missing or invalid date');

  final type = _parseType(_cell(raw, columns.type), amount: amount);
  final category = _cell(raw, columns.category);

  return (
    CsvTransactionRow(
      occurredAt: occurredAt,
      type: type,
      amountPaise: amount.absPaise,
      categoryName: category.isEmpty ? 'Other' : _unescapeFormula(category),
      accountName: _emptyToNull(_unescapeFormula(_cell(raw, columns.account))),
      payee: _emptyToNull(_unescapeFormula(_cell(raw, columns.payee))),
      note: _emptyToNull(_unescapeFormula(_cell(raw, columns.note))),
      source:
          _sourcesByName[_cell(raw, columns.origin).toLowerCase()] ??
          TransactionSource.manual,
    ),
    null,
  );
}

/// [hadSign] distinguishes a bare "480" (no sign) from an explicit "+480" -
/// only the latter should ever be read as "income" by [_parseType] when
/// there's no type column; a bare unsigned number defaults to expense.
class _ParsedAmount {
  final int absPaise;
  final bool hadSign;
  final bool isNegative;

  const _ParsedAmount({
    required this.absPaise,
    required this.hadSign,
    required this.isNegative,
  });
}

/// Why an amount cell was refused. Shown to the user in the import report.
const csvAmountMissing = 'missing amount';
const csvAmountFormula = 'amount is a formula, not a number';
const csvAmountNotNumber = 'amount is not a plain number';
const csvAmountZero = 'amount is zero';

/// A currency symbol or code written before or after the number.
const _currencyMarker =
    r'(?:₹|\$|€|£|¥|a\$|c\$|s\$|rs\.?|inr|usd|eur|gbp|aed|aud|cad|sgd|jpy)';
final _leadingCurrency = RegExp('^$_currencyMarker\\s*', caseSensitive: false);
final _trailingCurrency = RegExp(
  '\\s*$_currencyMarker\$',
  caseSensitive: false,
);

/// Digits with `.`/`,` and nothing else between them but a thousands
/// separator: a space, a no-break space (U+00A0), a thin space (U+2009), a
/// narrow no-break space (U+202F) or an apostrophe: "1,480.50", "1.234,56",
/// "1 234", "1'234.50", ".5". No letters, operators or exponents. The spaces
/// are written as escapes so an editor cannot flatten them into plain ones.
final _plainNumber = RegExp(
  '^(?:[0-9][0-9.,\'\u2019 \u00A0\u2009\u202F]*|[.,][0-9]+)\$',
);

/// Reads an amount cell strictly: an optional sign or accounting-style
/// parens ("(480.00)" is -480.00), an optional currency symbol or code, then
/// a plain number with thousands separators. Anything else is refused with
/// a reason instead of being "cleaned up".
///
/// It used to keep the digits and throw the rest away, so a formula cell
/// `=1+1` imported as 11.00 and scientific notation `1e5` as 15.00: wrong
/// money, saved silently. A zero amount is refused too: it is not a
/// transaction, and other apps export one for a blank or failed row.
(_ParsedAmount?, String?) _parseAmount(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return (null, csvAmountMissing);
  // A spreadsheet formula, or the lone apostrophe an export puts in front
  // of one to stop it running.
  if (s.startsWith('=') || s.startsWith('@')) return (null, csvAmountFormula);
  if (s.startsWith("'")) {
    final escaped = s.length > 1 && '=+-@'.contains(s[1]);
    return (null, escaped ? csvAmountFormula : csvAmountNotNumber);
  }

  var hadSign = false;
  var negative = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    hadSign = true;
    negative = true;
    s = s.substring(1, s.length - 1).trim();
  }
  // One sign, before or after a leading currency marker: "-₹480", "₹-480".
  String takeSign(String text) {
    if (hadSign || text.isEmpty) return text;
    if (text[0] == '-' || text[0] == '−') {
      hadSign = true;
      negative = true;
      return text.substring(1).trim();
    }
    if (text[0] == '+') {
      hadSign = true;
      return text.substring(1).trim();
    }
    return text;
  }

  s = takeSign(s);
  s = s.replaceFirst(_leadingCurrency, '');
  // Parens after the currency marker: "₹(480.00)".
  if (!hadSign && s.startsWith('(') && s.endsWith(')')) {
    hadSign = true;
    negative = true;
    s = s.substring(1, s.length - 1).trim();
  }
  s = takeSign(s);
  s = s.replaceFirst(_trailingCurrency, '').trim();

  if (!_plainNumber.hasMatch(s)) {
    // "1+1" after a leading "+" was taken, "2*3", "SUM(A1)".
    final formula = RegExp(r'[=+*()]').hasMatch(s);
    return (null, formula ? csvAmountFormula : csvAmountNotNumber);
  }

  // Shared with every amount field in the UI - see parseMoneyToMinorUnits
  // for how the decimal separator is decided.
  final absPaise = parseMoneyToMinorUnits(
    s.replaceAll(RegExp('[\'\u2019\u202F]'), ''),
  );
  if (absPaise == null) return (null, csvAmountNotNumber);
  if (absPaise == 0) return (null, csvAmountZero);

  return (
    _ParsedAmount(absPaise: absPaise, hadSign: hadSign, isNegative: negative),
    null,
  );
}

const _expenseTokens = {
  'expense',
  'exp',
  'debit',
  'dr',
  'withdrawal',
  'out',
  'spend',
  'spent',
  'payment',
};
const _incomeTokens = {
  'income',
  'inc',
  'credit',
  'cr',
  'deposit',
  'in',
  'earning',
  'salary',
};

/// Uses an explicit type column when it matches a known token; otherwise
/// falls back to the amount's sign (a common convention when there's no
/// separate type column at all), defaulting to expense when neither is
/// available - the common case for an expense-tracker import.
TransactionType _parseType(String raw, {required _ParsedAmount amount}) {
  final t = raw.trim().toLowerCase();
  if (_expenseTokens.contains(t)) return TransactionType.expense;
  if (_incomeTokens.contains(t)) return TransactionType.income;
  if (amount.hadSign) {
    return amount.isNegative ? TransactionType.expense : TransactionType.income;
  }
  return TransactionType.expense;
}

const _monthAbbrToNumber = {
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

DateTime? _parseDate(String raw) {
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw) ??
      _parseMonthNameDate(raw) ??
      _parseNumericDate(raw);
}

/// "15 Jan 2024", "15-Jan-2024", "Jan 15, 2024", "Jan 15 2024".
DateTime? _parseMonthNameDate(String s) {
  final dayFirst = RegExp(
    r'^(\d{1,2})[\s-]+([A-Za-z]{3,9})\.?,?[\s-]+(\d{4})$',
  ).firstMatch(s);
  if (dayFirst != null) {
    final month =
        _monthAbbrToNumber[dayFirst.group(2)!.toLowerCase().substring(0, 3)];
    final day = int.tryParse(dayFirst.group(1)!);
    final year = int.tryParse(dayFirst.group(3)!);
    if (month != null && day != null && year != null) {
      return _safeDate(year, month, day);
    }
    return null;
  }

  final monthFirst = RegExp(
    r'^([A-Za-z]{3,9})\.?[\s-]+(\d{1,2}),?[\s-]+(\d{4})$',
  ).firstMatch(s);
  if (monthFirst != null) {
    final month =
        _monthAbbrToNumber[monthFirst.group(1)!.toLowerCase().substring(0, 3)];
    final day = int.tryParse(monthFirst.group(2)!);
    final year = int.tryParse(monthFirst.group(3)!);
    if (month != null && day != null && year != null) {
      return _safeDate(year, month, day);
    }
  }
  return null;
}

/// Numeric dates with '/', '-' or '.' separators, year first or last, with
/// an optional trailing time. When the year comes last and the day/month
/// order is ambiguous (both <=12), defaults to day-first to match this
/// app's locale (India) - the >12 checks below resolve the unambiguous cases
/// (e.g. US-style MM/dd/yyyy) correctly regardless.
DateTime? _parseNumericDate(String s) {
  final m = RegExp(
    r'^(\d{1,4})[\/\-.](\d{1,2})[\/\-.](\d{1,4})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
  ).firstMatch(s);
  if (m == null) return null;

  final first = m.group(1)!;
  final second = int.parse(m.group(2)!);
  final third = m.group(3)!;
  final hour = int.tryParse(m.group(4) ?? '') ?? 0;
  final minute = int.tryParse(m.group(5) ?? '') ?? 0;
  final second_ = int.tryParse(m.group(6) ?? '') ?? 0;

  int year, month, day;
  if (first.length == 4) {
    year = int.parse(first);
    month = second;
    day = int.parse(third);
  } else if (third.length == 4) {
    year = int.parse(third);
    final a = int.parse(first);
    if (a > 12) {
      day = a;
      month = second;
    } else if (second > 12) {
      month = a;
      day = second;
    } else {
      day = a;
      month = second;
    }
  } else {
    return null; // two-digit year or otherwise unrecognized shape
  }

  final date = _safeDate(year, month, day);
  return date == null
      ? null
      : DateTime(date.year, date.month, date.day, hour, minute, second_);
}

/// Rejects an out-of-range month/day instead of letting [DateTime] silently
/// roll it into the next month (e.g. day 31 of a 30-day month).
DateTime? _safeDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  if (date.month != month || date.day != day) return null;
  return date;
}
