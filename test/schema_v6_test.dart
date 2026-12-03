import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';

/// The settings table exactly as it was at schema v5 (SMS capture columns,
/// no calculator pad column).
const _v5Settings =
    '''CREATE TABLE "settings" ("id" INTEGER NOT NULL, "display_name" TEXT NULL, "currency_code" TEXT NOT NULL DEFAULT 'INR', "month_start_day" INTEGER NOT NULL DEFAULT 1, "theme_mode" TEXT NOT NULL DEFAULT 'dark', "onboarding_complete" INTEGER NOT NULL DEFAULT 0 CHECK ("onboarding_complete" IN (0, 1)), "budget_alerts_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("budget_alerts_enabled" IN (0, 1)), "bill_reminders_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("bill_reminders_enabled" IN (0, 1)), "bill_reminder_lead_days" INTEGER NOT NULL DEFAULT 1, "sms_capture_enabled" INTEGER NOT NULL DEFAULT 0 CHECK ("sms_capture_enabled" IN (0, 1)), "sms_history_imported_at" INTEGER NULL, PRIMARY KEY ("id"))''';

AppDatabase _openV5() => AppDatabase(
  executor: NativeDatabase.memory(
    setup: (raw) {
      raw.execute(_v5Settings);
      raw.execute(
        "INSERT INTO settings (id, display_name, theme_mode) "
        "VALUES (1, 'Asha', 'light')",
      );
      raw.execute('PRAGMA user_version = 5');
    },
  ),
);

void main() {
  test('v5 -> v6 adds the calculator pad on, and keeps settings', () async {
    final db = _openV5();
    addTearDown(db.close);

    final settings = await db.settingsRepository.getSettings();
    expect(settings.calculatorPad, isTrue);
    expect(settings.displayName, 'Asha');
    expect(settings.themeMode, 'light');
  });

  test('the pad setting can be turned off and back on', () async {
    final db = _openV5();
    addTearDown(db.close);

    await db.settingsRepository.updateSettings(
      const SettingsCompanion(calculatorPad: Value(false)),
    );
    expect((await db.settingsRepository.getSettings()).calculatorPad, isFalse);
  });

  test('a fresh install has the calculator pad on', () async {
    final db = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db.close);

    expect((await db.settingsRepository.getSettings()).calculatorPad, isTrue);
  });
}
