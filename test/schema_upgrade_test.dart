// Upgrades from every schema version the app has shipped.
//
// test/schemas/vN.sql is the real DDL of version N, dumped from a database
// that version created. After a schema change: bump schemaVersion, add the
// migration step, write the new snapshot with
//   STAX_WRITE_SCHEMA=1 flutter test test/schema_upgrade_test.dart
// and commit test/schemas/v<new>.sql. Never edit an old snapshot.

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

File _snapshot(int version) => File('test/schemas/v$version.sql');

const _dumpSql =
    "SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL "
    "AND name NOT LIKE 'sqlite_%' "
    "ORDER BY CASE type WHEN 'table' THEN 0 ELSE 1 END, rowid";

String _squash(String sql) =>
    sql.replaceAll('"', '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The schema as comparable facts: each table's set of column and
/// constraint definitions, each index's statement. A set, because a column
/// added by ALTER TABLE lands last while a fresh create has it in
/// declaration order; nothing else may differ.
Future<Map<String, Set<String>>> _shape(AppDatabase db) async => {
  for (final row in await db.customSelect(_dumpSql).get())
    row.read<String>('name'): row.read<String>('type') == 'table'
        ? _definitions(row.read<String>('sql'))
        : {_squash(row.read<String>('sql'))},
};

/// The top-level comma-separated parts inside a CREATE TABLE's parentheses.
Set<String> _definitions(String createTable) {
  final body = createTable.substring(
    createTable.indexOf('(') + 1,
    createTable.lastIndexOf(')'),
  );
  final parts = <String>{};
  var depth = 0;
  var start = 0;
  for (var i = 0; i <= body.length; i++) {
    final ch = i == body.length ? ',' : body[i];
    if (ch == '(') depth++;
    if (ch == ')') depth--;
    if (ch == ',' && depth == 0) {
      parts.add(_squash(body.substring(start, i)));
      start = i + 1;
    }
  }
  return parts;
}

AppDatabase _fresh() =>
    AppDatabase(executor: NativeDatabase.memory(), seedOnCreate: false);

/// A database exactly as [version] left it, with a row in every table that
/// existed from the start. [claim] sets a different version number on it.
AppDatabase _openAt(int version, {int? claim, bool rows = true}) => AppDatabase(
  seedOnCreate: false,
  executor: NativeDatabase.memory(
    setup: (raw) {
      _snapshot(version)
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .forEach(raw.execute);
      if (rows) {
        raw.execute('''
INSERT INTO categories (id, name, color, icon, kind) VALUES (1, 'Food', '#FF7043', 'restaurant', 0);
INSERT INTO accounts (id, name, type, color) VALUES (1, 'Bank', 'bank', '#000000');
INSERT INTO recurring_rules (id, amount_paise, type, category_id, payee, frequency, next_run_at) VALUES (1, 49900, 0, 1, 'Rent', 2, 1769860800);
INSERT INTO transactions (id, amount_paise, type, category_id, account_id, payee, occurred_at, created_at, updated_at, recurring_rule_id) VALUES (1, 19950, 0, 1, 1, 'Cafe', 1700000000, 1700000000, 1700000000, 1);
INSERT INTO budgets (category_id, amount_paise, period_start, created_at) VALUES (1, 500000, 1698796800, 1700000000);
INSERT INTO tags (id, name, color) VALUES (1, 'Work', '#42A5F5');
INSERT INTO transaction_tags (transaction_id, tag_id) VALUES (1, 1);
''');
        if (version >= 2) {
          raw.execute(
            "INSERT INTO settings (id, display_name, theme_mode) "
            "VALUES (1, 'Asha', 'light')",
          );
        }
      }
      raw.execute('PRAGMA user_version = ${claim ?? version}');
    },
  ),
);

void main() {
  final current = _fresh().schemaVersion;
  late Map<String, Set<String>> freshShape;

  setUpAll(() async {
    final fresh = _fresh();
    if (Platform.environment['STAX_WRITE_SCHEMA'] == '1') {
      final rows = await fresh.customSelect(_dumpSql).get();
      _snapshot(current).writeAsStringSync(
        '${rows.map((r) => '${r.read<String>('sql')};').join('\n')}\n',
      );
    }
    freshShape = await _shape(fresh);
    await fresh.close();
  });

  test('a snapshot exists for every version, and the newest is what a fresh '
      'install creates', () async {
    for (var v = 1; v <= current; v++) {
      expect(_snapshot(v).existsSync(), isTrue, reason: 'v$v.sql');
    }
    expect(_snapshot(current + 1).existsSync(), isFalse);
    // Fails when a table changes without a version bump and a new snapshot.
    final db = _openAt(current, rows: false);
    addTearDown(db.close);
    expect(await _shape(db), freshShape);
  });

  for (var from = 1; from < current; from++) {
    test('v$from upgrades to the fresh schema, keeps every row, and takes '
        'writes', () async {
      final db = _openAt(from);
      addTearDown(db.close);

      expect(await _shape(db), freshShape);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), current);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);

      final txn = (await db.transactionRepository.getAll()).single;
      expect((txn.amountPaise, txn.payee, txn.accountId), (19950, 'Cafe', 1));
      expect(txn.recurringRuleId, 1);
      expect(txn.excludeFromBudget, isFalse);
      expect(
        (await db.tagRepository.tagsForTransaction(1)).single.name,
        'Work',
      );
      expect((await db.select(db.budgets).get()).single.amountPaise, 500000);

      // Before v4 there was no anchor: it is backfilled from the run day.
      // From v4 on the stored value (none here) is left alone.
      final rule = (await db.select(db.recurringRules).get()).single;
      expect(rule.anchorDay, from < 4 ? rule.nextRunAt.day : isNull);

      final settings = await db.settingsRepository.getSettings();
      if (from >= 2) expect(settings.displayName, 'Asha');
      expect(settings.smsCaptureEnabled, isFalse);

      // Columns and tables this version did not have accept writes.
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 100,
          type: TransactionType.expense,
          categoryId: 1,
          occurredAt: DateTime(2026, 7, 1),
          excludeFromBudget: const Value(true),
        ),
      );
      await db
          .into(db.merchantRules)
          .insert(
            MerchantRulesCompanion.insert(
              merchantKey: 'swiggy',
              kind: MerchantRuleKind.category,
            ),
          );
    });

    test('an upgrade from v$from that was interrupted can run again', () async {
      // Today's tables under an old version number: every "add" step meets
      // something that is already there.
      final db = _openAt(current, claim: from);
      addTearDown(db.close);
      expect(await _shape(db), freshShape);
      expect((await db.transactionRepository.getAll()).single.payee, 'Cafe');
    });
  }
}
