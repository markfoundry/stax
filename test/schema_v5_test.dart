import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

/// The v4 schema exactly as drift created it before SMS capture existed.
const _v4Schema = [
  '''CREATE TABLE "categories" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "name" TEXT NOT NULL, "color" TEXT NOT NULL, "icon" TEXT NOT NULL, "kind" INTEGER NOT NULL, "sort_order" INTEGER NOT NULL DEFAULT 0, "archived" INTEGER NOT NULL DEFAULT 0 CHECK ("archived" IN (0, 1)))''',
  '''CREATE TABLE "accounts" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "name" TEXT NOT NULL, "type" TEXT NOT NULL, "color" TEXT NOT NULL, "archived" INTEGER NOT NULL DEFAULT 0 CHECK ("archived" IN (0, 1)))''',
  '''CREATE TABLE "recurring_rules" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "amount_paise" INTEGER NOT NULL, "type" INTEGER NOT NULL, "category_id" INTEGER NOT NULL REFERENCES categories (id) ON DELETE RESTRICT, "account_id" INTEGER NULL REFERENCES accounts (id) ON DELETE SET NULL, "payee" TEXT NULL, "note" TEXT NULL, "frequency" INTEGER NOT NULL, "interval" INTEGER NOT NULL DEFAULT 1, "next_run_at" INTEGER NOT NULL, "anchor_day" INTEGER NULL, "end_at" INTEGER NULL, "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)))''',
  '''CREATE TABLE "transactions" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "amount_paise" INTEGER NOT NULL, "type" INTEGER NOT NULL, "category_id" INTEGER NOT NULL REFERENCES categories (id) ON DELETE RESTRICT, "account_id" INTEGER NULL REFERENCES accounts (id) ON DELETE SET NULL, "payee" TEXT NULL, "note" TEXT NULL, "occurred_at" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "source" INTEGER NOT NULL DEFAULT 0, "receipt_path" TEXT NULL, "recurring_rule_id" INTEGER NULL REFERENCES recurring_rules (id) ON DELETE SET NULL)''',
  '''CREATE TABLE "budgets" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "category_id" INTEGER NULL REFERENCES categories (id) ON DELETE CASCADE, "amount_paise" INTEGER NOT NULL, "period_type" INTEGER NOT NULL DEFAULT 0, "period_start" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, UNIQUE ("category_id", "period_start"))''',
  '''CREATE TABLE "tags" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "name" TEXT NOT NULL, "color" TEXT NOT NULL)''',
  '''CREATE TABLE "transaction_tags" ("transaction_id" INTEGER NOT NULL REFERENCES transactions (id) ON DELETE CASCADE, "tag_id" INTEGER NOT NULL REFERENCES tags (id) ON DELETE CASCADE, PRIMARY KEY ("transaction_id", "tag_id"))''',
  '''CREATE TABLE "settings" ("id" INTEGER NOT NULL, "display_name" TEXT NULL, "currency_code" TEXT NOT NULL DEFAULT 'INR', "month_start_day" INTEGER NOT NULL DEFAULT 1, "theme_mode" TEXT NOT NULL DEFAULT 'dark', "onboarding_complete" INTEGER NOT NULL DEFAULT 0 CHECK ("onboarding_complete" IN (0, 1)), "budget_alerts_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("budget_alerts_enabled" IN (0, 1)), "bill_reminders_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("bill_reminders_enabled" IN (0, 1)), "bill_reminder_lead_days" INTEGER NOT NULL DEFAULT 1, PRIMARY KEY ("id"))''',
  '''CREATE TABLE "savings_goals" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "name" TEXT NOT NULL, "target_paise" INTEGER NOT NULL, "saved_paise" INTEGER NOT NULL DEFAULT 0, "deadline" INTEGER NULL, "color" TEXT NOT NULL, "icon" TEXT NOT NULL, "created_at" INTEGER NOT NULL)''',
];

AppDatabase _openV4WithData() => AppDatabase(
  executor: NativeDatabase.memory(
    setup: (raw) {
      for (final ddl in _v4Schema) {
        raw.execute(ddl);
      }
      raw.execute(
        "INSERT INTO categories (id, name, color, icon, kind) "
        "VALUES (1, 'Food', '#FF7043', 'restaurant', 0)",
      );
      raw.execute(
        "INSERT INTO accounts (id, name, type, color) "
        "VALUES (1, 'Bank', 'bank', '#000000')",
      );
      raw.execute(
        "INSERT INTO transactions (amount_paise, type, category_id, "
        "account_id, payee, occurred_at, created_at, updated_at, source) "
        "VALUES (12345, 0, 1, 1, 'Cafe', 1700000000, 1700000000, "
        "1700000000, 2)",
      );
      raw.execute(
        "INSERT INTO settings (id, display_name, theme_mode) "
        "VALUES (1, 'Asha', 'light')",
      );
      raw.execute('PRAGMA user_version = 4');
    },
  ),
);

void main() {
  test('v4 -> v5 keeps every existing row and settings value', () async {
    final db = _openV4WithData();
    addTearDown(db.close);

    final txns = await db.transactionRepository.getAll();
    expect(txns, hasLength(1));
    expect(txns.single.amountPaise, 12345);
    expect(txns.single.payee, 'Cafe');
    expect(txns.single.source, TransactionSource.share);

    final settings = await db.settingsRepository.getSettings();
    expect(settings.displayName, 'Asha');
    expect(settings.themeMode, 'light');
    expect(settings.smsCaptureEnabled, isFalse);
    expect(settings.smsHistoryImportedAt, isNull);
  });

  test('v4 -> v5 creates the capture tables, ready for writes', () async {
    final db = _openV4WithData();
    addTearDown(db.close);

    await db
        .into(db.merchantRules)
        .insert(
          MerchantRulesCompanion.insert(
            merchantKey: 'swiggy',
            kind: MerchantRuleKind.category,
            categoryId: const Value(1),
          ),
        );
    await db
        .into(db.captureAccountLinks)
        .insert(
          CaptureAccountLinksCompanion.insert(last4: '1234', accountId: 1),
        );
    await db
        .into(db.pendingCaptures)
        .insert(
          PendingCapturesCompanion.insert(
            fingerprint: 'abc',
            status: CaptureStatus.pending,
            sender: 'AX-HDFCBK',
            amountPaise: 100,
            type: TransactionType.expense,
            occurredAt: DateTime(2026, 11, 8),
          ),
        );

    expect(await db.select(db.pendingCaptures).get(), hasLength(1));
    expect(await db.select(db.merchantRules).get(), hasLength(1));
    expect(await db.select(db.captureAccountLinks).get(), hasLength(1));
  });

  test('eraseAllData wipes captures, raw text and learned rules', () async {
    final db = _openV4WithData();
    addTearDown(db.close);
    await db
        .into(db.merchantRules)
        .insert(
          MerchantRulesCompanion.insert(
            merchantKey: 'swiggy',
            kind: MerchantRuleKind.ignore,
          ),
        );
    await db
        .into(db.captureAccountLinks)
        .insert(
          CaptureAccountLinksCompanion.insert(last4: '1234', accountId: 1),
        );
    await db
        .into(db.pendingCaptures)
        .insert(
          PendingCapturesCompanion.insert(
            fingerprint: 'abc',
            status: CaptureStatus.pending,
            rawText: const Value('secret alert text'),
            sender: 'AX-HDFCBK',
            amountPaise: 100,
            type: TransactionType.expense,
            occurredAt: DateTime(2026, 11, 8),
          ),
        );

    await db.eraseAllData();

    expect(await db.select(db.pendingCaptures).get(), isEmpty);
    expect(await db.select(db.merchantRules).get(), isEmpty);
    expect(await db.select(db.captureAccountLinks).get(), isEmpty);
  });

  test('a fresh install has SMS capture off', () async {
    final db = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db.close);
    final settings = await db.settingsRepository.getSettings();
    expect(settings.smsCaptureEnabled, isFalse);
  });

  test('TransactionSource.sms is appended as index 3', () {
    expect(TransactionSource.sms.index, 3);
    expect(TransactionSource.share.index, 2);
  });
}
