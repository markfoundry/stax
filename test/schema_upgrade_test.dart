// Upgrades from every schema version the app has ever shipped.
//
// test/schemas/vN.sql is the real DDL of version N, dumped from a database
// that version created. Each test builds that database, puts rows in it,
// lets today's AppDatabase migrate it, and checks the result is the same
// schema a fresh install gets, with the rows intact.
//
// After a schema change: bump schemaVersion, add the migration step, then
// write the new snapshot with
//   STAX_WRITE_SCHEMA=1 flutter test test/schema_upgrade_test.dart
// and commit test/schemas/v<new>.sql. Never edit an old snapshot.

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

const _dir = 'test/schemas';

File _snapshot(int version) => File('$_dir/v$version.sql');

List<String> _statements(int version) => _snapshot(version)
    .readAsLinesSync()
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

/// The schema as comparable facts: for each table the set of its column and
/// constraint definitions, and each index's statement. A set, because a
/// column added by ALTER TABLE lands last while a fresh create has it in
/// declaration order; nothing else may differ.
Future<Map<String, Set<String>>> _shape(AppDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT type, name, sql FROM sqlite_master "
        "WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%'",
      )
      .get();
  return {
    for (final row in rows)
      '${row.read<String>('type')} ${row.read<String>('name')}':
          row.read<String>('type') == 'table'
          ? _definitions(row.read<String>('sql'))
          : {_squash(row.read<String>('sql'))},
  };
}

String _squash(String sql) =>
    sql.replaceAll('"', '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The comma-separated definitions inside a CREATE TABLE's parentheses.
Set<String> _definitions(String createTable) {
  final body = createTable.substring(
    createTable.indexOf('(') + 1,
    createTable.lastIndexOf(')'),
  );
  final parts = <String>{};
  var depth = 0;
  var start = 0;
  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    if (ch == '(') depth++;
    if (ch == ')') depth--;
    if (ch == ',' && depth == 0) {
      parts.add(_squash(body.substring(start, i)));
      start = i + 1;
    }
  }
  parts.add(_squash(body.substring(start)));
  return parts;
}

Future<Map<String, Set<String>>> _freshShape() async {
  final fresh = AppDatabase(
    executor: NativeDatabase.memory(),
    seedOnCreate: false,
  );
  try {
    return await _shape(fresh);
  } finally {
    await fresh.close();
  }
}

/// A database exactly as version [version] left it, with one row in each
/// table that existed from the start (and a named settings row from v2 on).
AppDatabase _openAt(int version, {int? claimVersion}) => AppDatabase(
  seedOnCreate: false,
  executor: NativeDatabase.memory(
    setup: (raw) {
      for (final sql in _statements(version)) {
        raw.execute(sql);
      }
      raw.execute(
        "INSERT INTO categories (id, name, color, icon, kind) "
        "VALUES (1, 'Food', '#FF7043', 'restaurant', 0)",
      );
      raw.execute(
        "INSERT INTO accounts (id, name, type, color) "
        "VALUES (1, 'Bank', 'bank', '#000000')",
      );
      // 2026-01-31 12:00 UTC: a rule that runs on the 31st.
      raw.execute(
        'INSERT INTO recurring_rules (id, amount_paise, type, category_id, '
        "payee, frequency, next_run_at) VALUES (1, 49900, 0, 1, 'Rent', 2, "
        '1769860800)',
      );
      raw.execute(
        'INSERT INTO transactions (id, amount_paise, type, category_id, '
        'account_id, payee, occurred_at, created_at, updated_at, '
        "recurring_rule_id) VALUES (1, 19950, 0, 1, 1, 'Cafe', 1700000000, "
        '1700000000, 1700000000, 1)',
      );
      raw.execute(
        'INSERT INTO budgets (category_id, amount_paise, period_start, '
        'created_at) VALUES (1, 500000, 1698796800, 1700000000)',
      );
      raw.execute(
        "INSERT INTO tags (id, name, color) VALUES (1, 'Work', '#42A5F5')",
      );
      raw.execute(
        'INSERT INTO transaction_tags (transaction_id, tag_id) VALUES (1, 1)',
      );
      if (version >= 2) {
        raw.execute(
          "INSERT INTO settings (id, display_name, theme_mode) "
          "VALUES (1, 'Asha', 'light')",
        );
      }
      raw.execute('PRAGMA user_version = ${claimVersion ?? version}');
    },
  ),
);

void main() {
  final current = AppDatabase(
    executor: NativeDatabase.memory(),
    seedOnCreate: false,
  ).schemaVersion;

  test('there is a snapshot for every version up to the current one', () async {
    if (Platform.environment['STAX_WRITE_SCHEMA'] == '1') {
      final fresh = AppDatabase(
        executor: NativeDatabase.memory(),
        seedOnCreate: false,
      );
      final rows = await fresh
          .customSelect(
            "SELECT sql FROM sqlite_master WHERE sql IS NOT NULL "
            "AND name NOT LIKE 'sqlite_%' "
            "ORDER BY CASE type WHEN 'table' THEN 0 ELSE 1 END, rowid",
          )
          .get();
      await fresh.close();
      _snapshot(current).writeAsStringSync(
        '${rows.map((r) => '${r.read<String>('sql')};').join('\n')}\n',
      );
    }
    for (var v = 1; v <= current; v++) {
      expect(_snapshot(v).existsSync(), isTrue, reason: 'test/schemas/v$v.sql');
    }
    expect(
      _snapshot(current + 1).existsSync(),
      isFalse,
      reason: 'a snapshot newer than schemaVersion: bump schemaVersion',
    );
  });

  test('the newest snapshot is what a fresh install creates', () async {
    // Fails when a table changes without a version bump and a new snapshot.
    final db = AppDatabase(
      seedOnCreate: false,
      executor: NativeDatabase.memory(
        setup: (raw) {
          for (final sql in _statements(current)) {
            raw.execute(sql);
          }
          raw.execute('PRAGMA user_version = $current');
        },
      ),
    );
    addTearDown(db.close);
    expect(await _shape(db), await _freshShape());
  });

  for (var from = 1; from < current; from++) {
    group('upgrade from v$from', () {
      test('ends on the schema a fresh install has', () async {
        final db = _openAt(from);
        addTearDown(db.close);

        expect(await _shape(db), await _freshShape());
        final version = await db
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.read<int>('user_version'), current);
        final broken = await db.customSelect('PRAGMA foreign_key_check').get();
        expect(broken, isEmpty);
      });

      test('keeps every row and fills what the version did not have', () async {
        final db = _openAt(from);
        addTearDown(db.close);

        final txn = (await db.transactionRepository.getAll()).single;
        expect(txn.amountPaise, 19950);
        expect(txn.payee, 'Cafe');
        expect(txn.accountId, 1);
        expect(txn.recurringRuleId, 1);
        expect(txn.excludeFromBudget, isFalse);
        expect(
          (await db.tagRepository.tagsForTransaction(1)).single.name,
          'Work',
        );

        final rule = (await db.select(db.recurringRules).get()).single;
        expect(rule.amountPaise, 49900);
        // Before v4 there was no anchor: it is backfilled from the run day.
        // From v4 on the stored value (none here) is left alone.
        expect(rule.anchorDay, from < 4 ? rule.nextRunAt.day : isNull);

        expect((await db.select(db.budgets).get()).single.amountPaise, 500000);

        final settings = await db.settingsRepository.getSettings();
        if (from >= 2) {
          expect(settings.displayName, 'Asha');
          expect(settings.themeMode, 'light');
        }
        expect(settings.budgetAlertsEnabled, isTrue);
        expect(settings.billRemindersEnabled, isTrue);
        expect(settings.smsCaptureEnabled, isFalse);
        expect(await db.select(db.pendingCaptures).get(), isEmpty);
        expect(await db.select(db.savingsGoals).get(), isEmpty);
      });

      test('is ready for writes to old and new tables', () async {
        final db = _openAt(from);
        addTearDown(db.close);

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
                categoryId: const Value(1),
              ),
            );
        await db.settingsRepository.updateSettings(
          const SettingsCompanion(calculatorPad: Value(true)),
        );
        expect(
          (await db.settingsRepository.getSettings()).calculatorPad,
          isTrue,
        );
        expect(await db.transactionRepository.getAll(), hasLength(2));
      });
    });
  }

  test('an upgrade interrupted part-way can run again', () async {
    // Today's tables under an old version number: every "add" step meets
    // something that is already there.
    for (var claimed = 1; claimed < current; claimed++) {
      final db = _openAt(current, claimVersion: claimed);
      expect(
        await _shape(db),
        await _freshShape(),
        reason: 'claimed v$claimed',
      );
      expect((await db.transactionRepository.getAll()).single.payee, 'Cafe');
      await db.close();
    }
  });
}
