import '../../data/local/enums.dart';

/// One SMS as handed over by the native queue or inbox reader.
class RawSms {
  final String sender;
  final String body;
  final DateTime receivedAt;

  const RawSms({
    required this.sender,
    required this.body,
    required this.receivedAt,
  });

  /// Channel map: `sender` (String), `body` (String), `receivedAtMs` (int).
  factory RawSms.fromMap(Map<dynamic, dynamic> map) => RawSms(
    sender: (map['sender'] as String?) ?? '',
    body: (map['body'] as String?) ?? '',
    receivedAt: DateTime.fromMillisecondsSinceEpoch(
      (map['receivedAtMs'] as num?)?.toInt() ?? 0,
    ),
  );
}

/// The fields kept from a bank alert. Never holds the raw text.
class ParsedCapture {
  final int amountPaise;
  final TransactionType type;
  final String? merchantRaw;

  /// Normalized merchant name or VPA, the key for merchant rules.
  final String? merchantKey;
  final String? accountLast4;
  final DateTime occurredAt;

  /// 0..1, higher when merchant and account were both found.
  final double confidence;

  /// Card-bill payment or self transfer: suggested as skip.
  final bool looksLikeTransfer;

  const ParsedCapture({
    required this.amountPaise,
    required this.type,
    required this.merchantRaw,
    required this.merchantKey,
    required this.accountLast4,
    required this.occurredAt,
    required this.confidence,
    required this.looksLikeTransfer,
  });

  /// Stable id for dedupe: amount, type, account last-4, UTC minute and
  /// merchant key, joined in full (a short hash could collide and drop a
  /// real transaction). Holds no raw text.
  String get fingerprint => [
    amountPaise,
    type.name,
    accountLast4 ?? '',
    occurredAt.toUtc().millisecondsSinceEpoch ~/ 60000,
    merchantKey ?? '',
  ].join('|');
}

/// The DLT header without the 2-letter route prefix or -S/-T suffix:
/// HDFCBK for AX-HDFCBK, VM-HDFCBK-S and HDFCBK.
String senderHeader(String sender) {
  final parts = sender.trim().toUpperCase().split('-');
  return parts.length > 1 && parts.first.length == 2 ? parts[1] : parts.first;
}

/// Normalizes a merchant name or VPA into a rule key, e.g.
/// "Swiggy Pvt Ltd" -> "swiggy", "Shop.Name@okaxis" -> "shop.name@okaxis".
String? _merchantKey(String? raw) {
  if (raw == null) return null;
  final lower = raw.toLowerCase().trim();
  if (lower.contains('@')) return lower;
  final words = lower
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty && !_merchantNoise.contains(w));
  final key = words.join(' ');
  return key.isEmpty ? null : key;
}

const _merchantNoise = {
  'pvt',
  'ltd',
  'private',
  'limited',
  'india',
  'llp',
  'inc',
  'the',
};

/// Only service senders like `AX-HDFCBK` or `VM-SBIUPI`: letters, digits
/// and dashes with at least one letter. Phone numbers never qualify.
bool _isServiceSender(String sender) {
  final s = sender.trim();
  return _senderShape.hasMatch(s) && _letter.hasMatch(s);
}

final _senderShape = RegExp(r'^[A-Za-z0-9-]{3,20}$');
final _letter = RegExp('[A-Za-z]');
final _word = RegExp('[A-Za-z]{2,}');
final _spaces = RegExp(r'\s+');

/// Line breaks end a sentence, so Info: and balance lines stay separate.
final _lineBreak = RegExp(r'\s*[\r\n]+\s*');
final _infoSplit = RegExp(r'[-/:*]');

RegExp _ci(String pattern) => RegExp(pattern, caseSensitive: false);

final _securityWarning = _ci(
  r"(?:do not|don'?t|never|not to)\s+(?:share|disclose|reveal|give|tell|"
  r'provide)\b[^.]*',
);

/// Marketing wording that never appears in a real alert.
final _promoAlways = _ci(
  r'pre-?approved|apply now|limited period|congratulations|\bwin\b|'
  r'instant loan|loan of up ?to',
);

/// Wording a real alert can carry as a footer ("eligible to convert to EMI",
/// "personal loan EMI", "check offers"), so it only counts as a promotion
/// when the text cites no account or card ending in digits.
final _promoUnlessAccount = _ci(r'\boffers?\b|personal loan|\beligible\b');

final _reject = [
  _ci(r'\botp\b|one[\s-]time password|verification code|\bcode is\b'),
  _ci(r'\bfailed\b|\bdeclined\b|unsuccessful|could not be processed'),
  _ci(
    r'(will|to|going to) be (debited|deducted|charged)|'
    r'mandate (?:\w+ ){0,3}(created|registered|set ?up|approved|revoked|'
    r'cancel\w*|paused|modified|activated)|\bis due\b|due date|'
    r'minimum (amount )?due|\bdue on\b|\bdue by\b|scheduled (for|to)',
  ),
  _ci(r'collect request|has requested|requested (money|rs|inr)|request money'),
];

final _transfer = _ci(
  r'credit card (bill|payment)|towards (your )?[a-z ]{0,25}card|card bill|'
  r'\bcred\b|self transfer|own account|to self\b|between your accounts',
);

// "Transferred to your a/c" is money arriving; "transferred from a/c" is
// money leaving. Plain "transferred to <name>" stays a debit.
final _debit = _ci(
  r'\b(debited|deducted|charged|spent|paid|withdrawn|withdrawal|purchase|sent|dr|'
  r'(?:(?:was|has been) )?used (?:for|at)|'
  r'transferred to(?! (?:your|ur|my)\b)|'
  r'transferred from (?:(?:your|ur|my) )?(?:a/c|ac|acct|account))\b',
);
final _credit = _ci(
  r'\b(credited|received|deposited|cash deposit|cr|refund|'
  r'transferred to (?:your|ur|my) (?:a/c|ac|acct|account))\b',
);
final _refund = _ci(r'\b(refund(ed)?|reversal|reversed)\b');
final _cardPaymentReceipt = _ci(
  r'^(?!.*\b(?:refund(?:ed)?|reversal|reversed)\b).*\bpayment\b.{0,80}?\bcard\b',
);

final _amount = _ci(
  r'(?:\brs\.?|\binr|\u20b9|(?:debited|credited) by)\s*'
  r'([\d,]{0,14}\d(?!\d)(?:\.\d{1,2})?)',
);
final _amountSuffix = _ci(
  r'(?<![\w.,])([\d,]{0,14}\d(?!\d)(?:\.\d{1,2})?)\s*(?:inr|rs)\b',
);
final _balanceWord = _ci(
  r'\b(?:bal|balance|avl|avail\w*|limit|lmt|outstanding)\b',
);

/// A sentence end: a period after a letter or digit, then a space.
final _sentenceEnd = RegExp(r'[A-Za-z0-9)]\.\s|;');

final _account = _ci(
  r'(?:a/c|\bac\b|acct|account|card)(?:\s*no\.?)?(?:\s*ending(?:\s*with)?)?'
  r'\s*[:\-]?\s*[x*]*\d*?(\d{3,4})(?!\d)',
);

final _vpa = _ci(
  r'(?:\b(vpa|umn)\s*:?\s*)?\b([a-z0-9][\w.\-]*@[a-z][\w.\-]*[a-z])',
);
final _info = _ci(r'info\s*:?\s*([^\n]+?)(?:\.\s|\.$|$)');
const _stop =
    r'(?=\s+(?:on|dated|using|via|for|txn|avl|upi|from|has|is|was|to|and|'
    r'with|credited|debited|towards|thru|through|if)\b|\s+ref|\s*\(|\.\s|\.$|'
    r',|;|$)';
const _notSelf =
    r'(?!your\b|a/c|ac\b|acct\b|account\b|card\b|vpa\b|'
    r'rs\.?\s*\d|rs\b|inr|self\b)';
const _name = r"([a-z0-9&'._* -]+?)";
final _at = _ci('(?:\\bat|@)\\s+$_name$_stop');
final _to = _ci('\\bto\\s+$_notSelf$_name$_stop');
final _towards = _ci('\\btowards\\s+$_notSelf$_name$_stop');
final _from = _ci('\\b(?:from|by)\\s+$_notSelf$_name$_stop');
final _on = _ci('\\bon\\s+$_notSelf(?=[a-z])$_name$_stop');
final _creditedPayee = _ci(';\\s*$_name\\s+credited');

final _date = RegExp(
  r'\b(\d{1,2})(?:[-/](\d{1,2})[-/]|[-/ ]?([A-Za-z]{3})[-/ ]?)(\d{2,4})\b',
);
const _months = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

/// Generic, sender-agnostic bank alert parser. Returns null for anything
/// that is not a completed INR debit or credit.
ParsedCapture? parseSms(RawSms sms) {
  if (!_isServiceSender(sms.sender)) return null;
  final body = sms.body
      .replaceAll(_lineBreak, '. ')
      .replaceAll(_spaces, ' ')
      .trim();
  // A "do not share your OTP" footer on a real alert is not an OTP message.
  final screened = body.replaceAll(_securityWarning, ' ');
  if (_reject.any((r) => r.hasMatch(screened))) return null;
  if (_promoAlways.hasMatch(screened)) return null;
  if (_promoUnlessAccount.hasMatch(screened) &&
      _account.firstMatch(body) == null) {
    return null;
  }

  final amountPaise = _extractAmount(body);
  if (amountPaise == null || amountPaise <= 0) return null;
  final detected = _extractType(body);
  // A card bill payment seen from the card side ("payment received on your
  // card") is money moving between your own accounts, never income.
  final transfer =
      _transfer.hasMatch(body) ||
      (detected == TransactionType.income &&
          _cardPaymentReceipt.hasMatch(body));
  final type = detected ?? (transfer ? TransactionType.expense : null);
  if (type == null) return null;

  final merchantRaw = _extractMerchant(body, type);
  final last4 = _account.firstMatch(body)?.group(1);
  final merchantKey = _merchantKey(merchantRaw);
  return ParsedCapture(
    amountPaise: amountPaise,
    type: type,
    merchantRaw: merchantRaw,
    merchantKey: merchantKey,
    accountLast4: last4,
    occurredAt: _extractDate(body, sms.receivedAt),
    confidence:
        0.5 + (merchantKey != null ? 0.3 : 0) + (last4 != null ? 0.2 : 0),
    looksLikeTransfer: transfer,
  );
}

int? _extractAmount(String body) {
  // "250.00 INR" is only tried when no "Rs 250" style amount is present.
  for (final pattern in [_amount, _amountSuffix]) {
    for (final m in pattern.allMatches(body)) {
      if (_isBalanceFigure(body, m.start)) continue;
      final value = double.tryParse(m.group(1)!.replaceAll(',', ''));
      // A spoofed huge amount would overflow paise or SUM(); reject the SMS.
      if (value == null || !value.isFinite || value >= _maxRupees) return null;
      return (value * 100).round();
    }
  }
  return null;
}

/// True when a balance or limit word sits earlier in the same sentence, as
/// in "Available balance in A/c XX1234 is Rs 10,000.00". A transaction verb
/// between that word and the figure ("with Avl Bal Rs 10,000 is debited for
/// Rs 500") means the figure is the transaction, not the balance.
bool _isBalanceFigure(String body, int amountStart) {
  final lead = body.substring(
    amountStart < 60 ? 0 : amountStart - 60,
    amountStart,
  );
  final sentence = lead.substring(
    _sentenceEnd.allMatches(lead).lastOrNull?.end ?? 0,
  );
  final word = _balanceWord.allMatches(sentence).lastOrNull;
  if (word == null) return false;
  return !_txnVerb.hasMatch(sentence.substring(word.end));
}

final _txnVerb = _ci(
  r'\b(?:debited|credited|used|spent|paid|purchased|withdrawn|deducted|'
  r'charged|sent|received|transferred)\b',
);

const _maxRupees = 1e9;

TransactionType? _extractType(String body) {
  final debit = _debit.firstMatch(body)?.start;
  // A refund mentioned after a debit (e.g. a refund policy line) stays a debit.
  final refund = _refund.firstMatch(body)?.start;
  if (refund != null && (debit == null || refund < debit)) {
    return TransactionType.income;
  }
  final credit = _credit.firstMatch(body)?.start;
  if (debit == null && credit == null) return null;
  if (credit == null || (debit != null && debit < credit)) {
    return TransactionType.expense;
  }
  return TransactionType.income;
}

String? _extractMerchant(String body, TransactionType type) {
  final vpa = _extractVpa(body);
  if (vpa != null) return vpa;
  final info = _info.firstMatch(body)?.group(1);
  if (info != null) {
    final parts = info.split(_infoSplit).map((p) => p.trim()).where(_isName);
    if (parts.isNotEmpty) return parts.last;
  }
  final patterns = type == TransactionType.expense
      ? [_at, _to, _towards, _creditedPayee, _on]
      : [_from, _at];
  for (final p in patterns) {
    for (final m in p.allMatches(body)) {
      final hit = m.group(1)!.trim();
      if (_isName(hit)) return hit;
    }
  }
  return null;
}

/// A support email (care@hdfcbank.com), not a UPI handle.
final _webAddress = _ci(r'@[^@]*\.(?:com|net|org|in|co|io)$');

/// "credited to your VPA me@bank": the user's own handle, not the payer.
final _ownVpaLead = _ci(r'\b(?:your|ur|my)\s+$');

/// The first counterparty VPA in [body]. A UPI mandate number (`UMN: abc@bank`) is a
/// reference, not a counterparty.
String? _extractVpa(String body) {
  for (final m in _vpa.allMatches(body)) {
    final handle = m.group(2)!;
    if (m.group(1)?.toLowerCase() == 'umn' || _webAddress.hasMatch(handle)) {
      continue;
    }
    final before = body.substring(m.start < 8 ? 0 : m.start - 8, m.start);
    if (_ownVpaLead.hasMatch(before)) continue;
    return handle;
  }
  return null;
}

/// Has a word and is not a payment-rail token like UPI or NEFT.
bool _isName(String s) =>
    _word.hasMatch(s) && !_infoNoise.contains(s.toLowerCase());

const _infoNoise = {
  'upi',
  'p2m',
  'p2a',
  'dr',
  'cr',
  'imps',
  'neft',
  'rtgs',
  'ref',
  'atm',
};

DateTime _extractDate(String body, DateTime receivedAt) {
  for (final m in _date.allMatches(body)) {
    final date = _validDate(m, receivedAt);
    if (date != null) return date;
  }
  return receivedAt;
}

DateTime? _validDate(RegExpMatch m, DateTime receivedAt) {
  final day = int.parse(m.group(1)!);
  final month =
      int.tryParse(m.group(2) ?? '') ??
      (_months.indexOf(m.group(3)!.toLowerCase()) + 1);
  var year = int.parse(m.group(4)!);
  if (year < 100) year += 2000;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day, receivedAt.hour, receivedAt.minute);
  if (date.month != month) return null;
  final sameDay =
      date.year == receivedAt.year &&
      date.month == receivedAt.month &&
      date.day == receivedAt.day;
  if (sameDay || date.isAfter(receivedAt)) return receivedAt;
  // An older date in the text keeps receivedAt's time so the fingerprint
  // stays the same across live capture and inbox import.
  return receivedAt.difference(date).inDays > 40 ? null : date;
}
