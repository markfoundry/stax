import 'dart:convert';
import 'dart:typed_data';

import '../../data/local/app_database.dart';
import '../../data/local/enums.dart';

/// The `format` value every v2+ backup carries. v1 files predate it and are
/// recognised by `app: stax` instead.
const backupFormatName = 'stax-backup';

/// Newest backup version this build reads and writes.
const backupVersion = 2;

/// Anything bigger than this is not a Stax backup (a heavy user's file is a
/// few MB), and reading it whole would risk running out of memory.
const backupMaxBytes = 50 * 1024 * 1024;

const _maxId = 2147483647;
const _minSupportedVersion = 1;

/// A backup file that cannot be restored. [message] is plain language and is
/// shown to the user as is.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The preference columns a backup carries. SMS capture state and the
/// onboarding flag are device state, not user data, so they stay out and a
/// restore leaves this phone's values alone.
class BackupSettings {
  const BackupSettings({
    this.displayName,
    this.currencyCode = 'INR',
    this.monthStartDay = 1,
    this.themeMode = 'dark',
    this.budgetAlertsEnabled = true,
    this.billRemindersEnabled = true,
    this.billReminderLeadDays = 1,
  });

  final String? displayName;
  final String currencyCode;
  final int monthStartDay;
  final String themeMode;
  final bool budgetAlertsEnabled;
  final bool billRemindersEnabled;
  final int billReminderLeadDays;

  factory BackupSettings.fromRow(AppSettings s) => BackupSettings(
    displayName: s.displayName,
    currencyCode: s.currencyCode,
    monthStartDay: s.monthStartDay,
    themeMode: s.themeMode,
    budgetAlertsEnabled: s.budgetAlertsEnabled,
    billRemindersEnabled: s.billRemindersEnabled,
    billReminderLeadDays: s.billReminderLeadDays,
  );

  Map<String, Object?> toJson() => {
    'displayName': displayName,
    'currencyCode': currencyCode,
    'monthStartDay': monthStartDay,
    'themeMode': themeMode,
    'budgetAlertsEnabled': budgetAlertsEnabled,
    'billRemindersEnabled': billRemindersEnabled,
    'billReminderLeadDays': billReminderLeadDays,
  };

  @override
  bool operator ==(Object other) =>
      other is BackupSettings && _sameJson(toJson(), other.toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

bool _sameJson(Map<String, Object?> a, Map<String, Object?> b) =>
    a.length == b.length && a.keys.every((k) => a[k] == b[k]);

/// A whole backup in typed form. [parse] builds one from file bytes and
/// validates everything up front; [toJson] writes one back out.
///
/// The optional sections are null when the file does not carry them (a v1
/// file has no tags, goals, settings or merchant rules). A restore leaves
/// those tables as they are instead of emptying them.
class BackupData {
  const BackupData({
    required this.version,
    this.exportedAt,
    this.appVersion,
    required this.categories,
    required this.accounts,
    required this.transactions,
    required this.budgets,
    required this.recurringRules,
    this.tags,
    this.transactionTags,
    this.savingsGoals,
    this.settings,
    this.merchantRules,
    this.captureAccountLinks,
  });

  final int version;
  final DateTime? exportedAt;
  final String? appVersion;

  final List<Category> categories;
  final List<Account> accounts;
  final List<Transaction> transactions;
  final List<Budget> budgets;
  final List<RecurringRule> recurringRules;

  final List<Tag>? tags;
  final List<TransactionTag>? transactionTags;
  final List<SavingsGoal>? savingsGoals;
  final BackupSettings? settings;
  final List<MerchantRule>? merchantRules;
  final List<CaptureAccountLink>? captureAccountLinks;

  /// True when the file is a pre-v2 backup that lacks some sections.
  bool get isLegacy => version < 2;

  /// Earliest and latest transaction dates, or null with no transactions.
  ({DateTime first, DateTime last})? get dateRange {
    if (transactions.isEmpty) return null;
    var first = transactions.first.occurredAt;
    var last = first;
    for (final t in transactions) {
      if (t.occurredAt.isBefore(first)) first = t.occurredAt;
      if (t.occurredAt.isAfter(last)) last = t.occurredAt;
    }
    return (first: first.toLocal(), last: last.toLocal());
  }

  Map<String, Object?> toJson({
    required String appVersion,
    required int schemaVersion,
    required DateTime exportedAt,
  }) => {
    'format': backupFormatName,
    'version': backupVersion,
    'appVersion': appVersion,
    'schemaVersion': schemaVersion,
    'exportedAt': _iso(exportedAt),
    'data': {
      'categories': [for (final c in categories) _categoryJson(c)],
      'accounts': [for (final a in accounts) _accountJson(a)],
      'transactions': [for (final t in transactions) _transactionJson(t)],
      'tags': [for (final t in tags ?? const <Tag>[]) _tagJson(t)],
      'transactionTags': [
        for (final l in transactionTags ?? const <TransactionTag>[])
          {'transactionId': l.transactionId, 'tagId': l.tagId},
      ],
      'budgets': [for (final b in budgets) _budgetJson(b)],
      'recurringRules': [for (final r in recurringRules) _ruleJson(r)],
      'savingsGoals': [
        for (final g in savingsGoals ?? const <SavingsGoal>[]) _goalJson(g),
      ],
      'settings': (settings ?? const BackupSettings()).toJson(),
      'merchantRules': [
        for (final m in merchantRules ?? const <MerchantRule>[])
          _merchantRuleJson(m),
      ],
      'captureAccountLinks': [
        for (final l in captureAccountLinks ?? const <CaptureAccountLink>[])
          {'last4': l.last4, 'accountId': l.accountId},
      ],
    },
  };

  /// Reads and fully validates a backup file. Throws
  /// [BackupFormatException] before anything could have been touched.
  static BackupData parse(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const BackupFormatException('This file is empty.');
    }
    if (bytes.length > backupMaxBytes) {
      throw const BackupFormatException(
        'This file is too big to be a Stax backup (over 50 MB).',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const BackupFormatException(
        'This is not a Stax backup. Pick the .json file saved by Back up now.',
      );
    }
    return _parseDecoded(decoded);
  }
}

BackupData _parseDecoded(Object? decoded) {
  if (decoded is! Map<String, dynamic>) {
    throw const BackupFormatException(
      'This is not a Stax backup. Pick the .json file saved by Back up now.',
    );
  }
  final isV2 = decoded['format'] == backupFormatName;
  final isV1 = decoded['app'] == 'stax' && decoded['format'] == null;
  if (!isV2 && !isV1) {
    throw const BackupFormatException(
      'This is not a Stax backup. Pick the .json file saved by Back up now.',
    );
  }
  final version = decoded['version'];
  if (version is! int || version < _minSupportedVersion) {
    throw const BackupFormatException('This backup has no valid version.');
  }
  if (version > backupVersion) {
    throw const BackupFormatException(
      'This backup was made by a newer version of Stax. Update Stax, then try again.',
    );
  }
  if (isV2 ? version < 2 : version != 1) {
    throw const BackupFormatException('This backup has no valid version.');
  }

  final Map<String, dynamic> data;
  if (isV2) {
    final raw = decoded['data'];
    if (raw is! Map<String, dynamic>) {
      throw const BackupFormatException('This backup has no data section.');
    }
    data = raw;
  } else {
    data = decoded;
  }

  // v1 covers five tables; every other section is optional there. A v2 file
  // always writes all of them, so a missing one means a damaged file.
  const v1Sections = [
    'categories',
    'accounts',
    'transactions',
    'budgets',
    'recurringRules',
  ];
  const v2OnlySections = [
    'tags',
    'transactionTags',
    'savingsGoals',
    'settings',
    'merchantRules',
    'captureAccountLinks',
  ];
  for (final key in [...v1Sections, if (isV2) ...v2OnlySections]) {
    if (data[key] == null) {
      throw BackupFormatException('This backup is missing its "$key" section.');
    }
  }

  final legacy = !isV2;
  final categories = _rows(data, 'categories', _category);
  final accounts = _rows(data, 'accounts', _account);
  final transactions = _rows(data, 'transactions', _transaction);
  final budgets = _rows(data, 'budgets', _budget);
  final recurringRules = _rows(data, 'recurringRules', (r) => _rule(r, legacy));
  final tags = isV2 ? _rows(data, 'tags', _tag) : null;
  final transactionTags = isV2
      ? _rows(data, 'transactionTags', _transactionTag)
      : null;
  final goals = isV2 ? _rows(data, 'savingsGoals', _goal) : null;
  final merchantRules = isV2
      ? _rows(data, 'merchantRules', _merchantRule)
      : null;
  final links = isV2 ? _rows(data, 'captureAccountLinks', _captureLink) : null;
  final settings = isV2 ? _settings(data['settings']) : null;

  final exportedAt = decoded['exportedAt'] is String
      ? DateTime.tryParse(decoded['exportedAt'] as String)
      : null;
  final appVersion = decoded['appVersion'];

  final backup = BackupData(
    version: version,
    exportedAt: exportedAt,
    appVersion: appVersion is String ? appVersion : null,
    categories: categories,
    accounts: accounts,
    transactions: transactions,
    budgets: budgets,
    recurringRules: recurringRules,
    tags: tags,
    transactionTags: transactionTags,
    savingsGoals: goals,
    settings: settings,
    merchantRules: merchantRules,
    captureAccountLinks: links,
  );

  if (categories.isEmpty) {
    throw const BackupFormatException(
      'This backup has no categories, so it cannot be restored.',
    );
  }
  if (transactions.isEmpty &&
      budgets.isEmpty &&
      recurringRules.isEmpty &&
      (goals ?? const []).isEmpty) {
    throw const BackupFormatException(
      'This backup has no transactions, budgets or goals, so there is nothing to restore.',
    );
  }
  _checkIntegrity(backup);
  return backup;
}

// --- integrity ---

void _checkIntegrity(BackupData b) {
  final categoryIds = _uniqueIds('categories', b.categories.map((c) => c.id));
  final accountIds = _uniqueIds('accounts', b.accounts.map((a) => a.id));
  final ruleIds = _uniqueIds(
    'recurringRules',
    b.recurringRules.map((r) => r.id),
  );
  final transactionIds = _uniqueIds(
    'transactions',
    b.transactions.map((t) => t.id),
  );
  _uniqueIds('budgets', b.budgets.map((x) => x.id));

  for (final t in b.transactions) {
    _must(categoryIds, t.categoryId, 'transaction ${t.id}', 'category');
    _mustOrNull(accountIds, t.accountId, 'transaction ${t.id}', 'account');
    _mustOrNull(
      ruleIds,
      t.recurringRuleId,
      'transaction ${t.id}',
      'recurring rule',
    );
  }
  for (final r in b.recurringRules) {
    _must(categoryIds, r.categoryId, 'recurring rule ${r.id}', 'category');
    _mustOrNull(accountIds, r.accountId, 'recurring rule ${r.id}', 'account');
  }
  final budgetKeys = <String>{};
  for (final x in b.budgets) {
    _mustOrNull(categoryIds, x.categoryId, 'budget ${x.id}', 'category');
    if (x.categoryId != null) {
      final key =
          '${x.categoryId}|${x.periodStart.millisecondsSinceEpoch ~/ 1000}';
      if (!budgetKeys.add(key)) {
        throw BackupFormatException(
          'Budget ${x.id}: two budgets cover the same category and month.',
        );
      }
    }
  }

  final tagIds = _uniqueIds('tags', (b.tags ?? const []).map((t) => t.id));
  _uniqueIds('savingsGoals', (b.savingsGoals ?? const []).map((g) => g.id));
  final linkKeys = <String>{};
  for (final l in b.transactionTags ?? const <TransactionTag>[]) {
    _must(transactionIds, l.transactionId, 'tag link', 'transaction');
    _must(tagIds, l.tagId, 'tag link', 'tag');
    if (!linkKeys.add('${l.transactionId}|${l.tagId}')) {
      throw BackupFormatException(
        'Transaction ${l.transactionId} has the same tag twice.',
      );
    }
  }
  final ruleKeys = <String>{};
  for (final m in b.merchantRules ?? const <MerchantRule>[]) {
    if (!ruleKeys.add(m.merchantKey)) {
      throw const BackupFormatException(
        'The same merchant rule appears twice.',
      );
    }
    _mustOrNull(categoryIds, m.categoryId, 'merchant rule', 'category');
  }
  final linkLast4 = <String>{};
  for (final l in b.captureAccountLinks ?? const <CaptureAccountLink>[]) {
    if (!linkLast4.add(l.last4)) {
      throw const BackupFormatException(
        'The same linked account appears twice.',
      );
    }
    _must(accountIds, l.accountId, 'linked account', 'account');
  }
}

Set<int> _uniqueIds(String table, Iterable<int> ids) {
  final seen = <int>{};
  for (final id in ids) {
    if (!seen.add(id)) {
      throw BackupFormatException('$table: id $id appears more than once.');
    }
  }
  return seen;
}

void _must(Set<int> ids, int id, String owner, String target) {
  if (!ids.contains(id)) {
    throw BackupFormatException(
      'The $owner points to a $target ($id) that is not in the backup.',
    );
  }
}

void _mustOrNull(Set<int> ids, int? id, String owner, String target) {
  if (id != null) _must(ids, id, owner, target);
}

// --- row readers ---

final _hexColor = RegExp(r'^#?[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$');

class _Row {
  _Row(this._map, this._where);

  final Map<String, dynamic> _map;
  final String _where;

  Never _bad(String key, String why) =>
      throw BackupFormatException('$_where: "$key" $why.');

  int id([String key = 'id']) {
    final v = intOf(key);
    if (v < 1 || v > _maxId) _bad(key, 'is out of range');
    return v;
  }

  int intOf(String key) {
    final v = _map[key];
    if (v is! int) _bad(key, 'must be a whole number');
    return v;
  }

  int intOr(String key, int fallback) =>
      _map[key] == null ? fallback : intOf(key);

  int? intOrNull(String key) => _map[key] == null ? null : intOf(key);

  int? idOrNull(String key) => _map[key] == null ? null : id(key);

  String text(String key, {int min = 0, int? max}) {
    final v = _map[key];
    if (v is! String) _bad(key, 'must be text');
    if (v.length < min || (max != null && v.length > max)) {
      _bad(key, 'has the wrong length');
    }
    return v;
  }

  String textOr(String key, String fallback, {int min = 0, int? max}) =>
      _map[key] == null ? fallback : text(key, min: min, max: max);

  String? textOrNull(String key) {
    final v = _map[key];
    if (v == null) return null;
    if (v is! String) _bad(key, 'must be text');
    return v;
  }

  String color(String key) {
    final v = text(key);
    if (!_hexColor.hasMatch(v)) _bad(key, 'is not a colour');
    return v;
  }

  bool boolOr(String key, bool fallback) {
    final v = _map[key];
    if (v == null) return fallback;
    if (v is! bool) _bad(key, 'must be true or false');
    return v;
  }

  DateTime date(String key) {
    final v = _map[key];
    final parsed = v is String ? DateTime.tryParse(v) : null;
    if (parsed == null) _bad(key, 'is not a date');
    return parsed;
  }

  DateTime dateOr(String key, DateTime fallback) =>
      _map[key] == null ? fallback : date(key);

  DateTime? dateOrNull(String key) => _map[key] == null ? null : date(key);

  T enumOf<T extends Enum>(String key, List<T> values, {T? fallback}) {
    final v = _map[key];
    if (v == null && fallback != null) return fallback;
    final found = v is String ? values.asNameMap()[v] : null;
    if (found == null) _bad(key, 'is not a known value');
    return found;
  }
}

List<T> _rows<T>(Map<String, dynamic> data, String key, T Function(_Row) read) {
  final raw = data[key];
  if (raw is! List) {
    throw BackupFormatException('This backup has a damaged "$key" section.');
  }
  return [
    for (var i = 0; i < raw.length; i++)
      read(
        _Row(
          raw[i] is Map<String, dynamic>
              ? raw[i] as Map<String, dynamic>
              : throw BackupFormatException('$key #${i + 1}: not an entry.'),
          '$key #${i + 1}',
        ),
      ),
  ];
}

Category _category(_Row r) => Category(
  id: r.id(),
  name: r.text('name', min: 1, max: 64),
  color: r.color('color'),
  icon: r.text('icon'),
  kind: r.enumOf('kind', CategoryKind.values),
  sortOrder: r.intOr('sortOrder', 0),
  archived: r.boolOr('archived', false),
);

Account _account(_Row r) => Account(
  id: r.id(),
  name: r.text('name', min: 1, max: 64),
  type: r.text('type'),
  color: r.color('color'),
  archived: r.boolOr('archived', false),
);

Transaction _transaction(_Row r) {
  final occurredAt = r.date('occurredAt');
  return Transaction(
    id: r.id(),
    amountPaise: r.intOf('amountPaise'),
    type: r.enumOf('type', TransactionType.values),
    categoryId: r.id('categoryId'),
    accountId: r.idOrNull('accountId'),
    payee: r.textOrNull('payee'),
    note: r.textOrNull('note'),
    occurredAt: occurredAt,
    createdAt: r.dateOr('createdAt', occurredAt),
    updatedAt: r.dateOr('updatedAt', occurredAt),
    source: r.enumOf(
      'source',
      TransactionSource.values,
      fallback: TransactionSource.manual,
    ),
    receiptPath: r.textOrNull('receiptPath'),
    recurringRuleId: r.idOrNull('recurringRuleId'),
  );
}

Budget _budget(_Row r) {
  final periodStart = r.date('periodStart');
  return Budget(
    id: r.id(),
    categoryId: r.idOrNull('categoryId'),
    amountPaise: r.intOf('amountPaise'),
    periodType: r.enumOf(
      'periodType',
      BudgetPeriodType.values,
      fallback: BudgetPeriodType.monthly,
    ),
    periodStart: periodStart,
    createdAt: r.dateOr('createdAt', periodStart),
  );
}

RecurringRule _rule(_Row r, bool legacy) {
  final nextRunAt = r.date('nextRunAt');
  final interval = r.intOr('interval', 1);
  if (interval < 1) r._bad('interval', 'must be at least 1');
  var anchorDay = r.intOrNull('anchorDay');
  if (anchorDay != null && (anchorDay < 1 || anchorDay > 31)) {
    r._bad('anchorDay', 'must be a day of the month');
  }
  // v1 files never wrote the anchor; the schema upgrade backfilled it from
  // the day the rule next runs on, so do the same here.
  if (legacy) anchorDay ??= nextRunAt.toLocal().day;
  return RecurringRule(
    id: r.id(),
    amountPaise: r.intOf('amountPaise'),
    type: r.enumOf('type', TransactionType.values),
    categoryId: r.id('categoryId'),
    accountId: r.idOrNull('accountId'),
    payee: r.textOrNull('payee'),
    note: r.textOrNull('note'),
    frequency: r.enumOf('frequency', RecurringFrequency.values),
    interval: interval,
    nextRunAt: nextRunAt,
    anchorDay: anchorDay,
    endAt: r.dateOrNull('endAt'),
    active: r.boolOr('active', true),
  );
}

Tag _tag(_Row r) => Tag(
  id: r.id(),
  name: r.text('name', min: 1, max: 64),
  color: r.color('color'),
);

TransactionTag _transactionTag(_Row r) =>
    TransactionTag(transactionId: r.id('transactionId'), tagId: r.id('tagId'));

SavingsGoal _goal(_Row r) => SavingsGoal(
  id: r.id(),
  name: r.text('name', min: 1, max: 64),
  targetPaise: r.intOf('targetPaise'),
  savedPaise: r.intOr('savedPaise', 0),
  deadline: r.dateOrNull('deadline'),
  color: r.color('color'),
  icon: r.text('icon'),
  createdAt: r.dateOr('createdAt', DateTime.now()),
);

MerchantRule _merchantRule(_Row r) => MerchantRule(
  merchantKey: r.text('merchantKey', min: 1),
  kind: r.enumOf('kind', MerchantRuleKind.values),
  categoryId: r.idOrNull('categoryId'),
  autoAdd: r.boolOr('autoAdd', false),
  trustedSender: r.textOrNull('trustedSender'),
  maxConfirmedPaise: r.intOr('maxConfirmedPaise', 0),
  updatedAt: r.dateOr('updatedAt', DateTime.now()),
);

CaptureAccountLink _captureLink(_Row r) => CaptureAccountLink(
  last4: r.text('last4', min: 1),
  accountId: r.id('accountId'),
);

BackupSettings _settings(Object? raw) {
  if (raw is! Map<String, dynamic>) {
    throw const BackupFormatException(
      'This backup has a damaged "settings" section.',
    );
  }
  final r = _Row(raw, 'settings');
  const defaults = BackupSettings();
  final theme = r.textOr('themeMode', defaults.themeMode);
  if (!const {'system', 'light', 'dark'}.contains(theme)) {
    r._bad('themeMode', 'is not a known value');
  }
  final monthStart = r.intOr('monthStartDay', defaults.monthStartDay);
  if (monthStart < 1 || monthStart > 31) {
    r._bad('monthStartDay', 'must be a day of the month');
  }
  final leadDays = r.intOr(
    'billReminderLeadDays',
    defaults.billReminderLeadDays,
  );
  if (leadDays < 0 || leadDays > 30) {
    r._bad('billReminderLeadDays', 'is out of range');
  }
  final currency = r.textOr(
    'currencyCode',
    defaults.currencyCode,
    min: 1,
    max: 8,
  );
  return BackupSettings(
    displayName: r.textOrNull('displayName'),
    currencyCode: currency,
    monthStartDay: monthStart,
    themeMode: theme,
    budgetAlertsEnabled: r.boolOr(
      'budgetAlertsEnabled',
      defaults.budgetAlertsEnabled,
    ),
    billRemindersEnabled: r.boolOr(
      'billRemindersEnabled',
      defaults.billRemindersEnabled,
    ),
    billReminderLeadDays: leadDays,
  );
}

// --- row writers ---

/// UTC with a zone marker, so the same instant comes back whatever time
/// zone the restoring phone is in.
String _iso(DateTime d) => d.toUtc().toIso8601String();

Map<String, Object?> _categoryJson(Category c) => {
  'id': c.id,
  'name': c.name,
  'color': c.color,
  'icon': c.icon,
  'kind': c.kind.name,
  'sortOrder': c.sortOrder,
  'archived': c.archived,
};

Map<String, Object?> _accountJson(Account a) => {
  'id': a.id,
  'name': a.name,
  'type': a.type,
  'color': a.color,
  'archived': a.archived,
};

Map<String, Object?> _transactionJson(Transaction t) => {
  'id': t.id,
  'amountPaise': t.amountPaise,
  'type': t.type.name,
  'categoryId': t.categoryId,
  'accountId': t.accountId,
  'payee': t.payee,
  'note': t.note,
  'occurredAt': _iso(t.occurredAt),
  'createdAt': _iso(t.createdAt),
  'updatedAt': _iso(t.updatedAt),
  'source': t.source.name,
  'receiptPath': t.receiptPath,
  'recurringRuleId': t.recurringRuleId,
};

Map<String, Object?> _tagJson(Tag t) => {
  'id': t.id,
  'name': t.name,
  'color': t.color,
};

Map<String, Object?> _budgetJson(Budget b) => {
  'id': b.id,
  'categoryId': b.categoryId,
  'amountPaise': b.amountPaise,
  'periodType': b.periodType.name,
  'periodStart': _iso(b.periodStart),
  'createdAt': _iso(b.createdAt),
};

Map<String, Object?> _ruleJson(RecurringRule r) => {
  'id': r.id,
  'amountPaise': r.amountPaise,
  'type': r.type.name,
  'categoryId': r.categoryId,
  'accountId': r.accountId,
  'payee': r.payee,
  'note': r.note,
  'frequency': r.frequency.name,
  'interval': r.interval,
  'nextRunAt': _iso(r.nextRunAt),
  'anchorDay': r.anchorDay,
  'endAt': r.endAt == null ? null : _iso(r.endAt!),
  'active': r.active,
};

Map<String, Object?> _goalJson(SavingsGoal g) => {
  'id': g.id,
  'name': g.name,
  'targetPaise': g.targetPaise,
  'savedPaise': g.savedPaise,
  'deadline': g.deadline == null ? null : _iso(g.deadline!),
  'color': g.color,
  'icon': g.icon,
  'createdAt': _iso(g.createdAt),
};

Map<String, Object?> _merchantRuleJson(MerchantRule m) => {
  'merchantKey': m.merchantKey,
  'kind': m.kind.name,
  'categoryId': m.categoryId,
  'autoAdd': m.autoAdd,
  'trustedSender': m.trustedSender,
  'maxConfirmedPaise': m.maxConfirmedPaise,
  'updatedAt': _iso(m.updatedAt),
};
