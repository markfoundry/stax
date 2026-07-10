import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  test(
    'a fresh database already has the id=1 row with schema defaults',
    () async {
      db = openTestDatabase();

      final settings = await db.settingsRepository.getSettings();

      expect(settings.id, 1);
      expect(settings.displayName, isNull);
      expect(settings.currencyCode, 'INR');
      expect(settings.monthStartDay, 1);
      expect(settings.themeMode, 'dark');
      expect(settings.onboardingComplete, isFalse);
      expect(settings.budgetAlertsEnabled, isTrue);
      expect(settings.billRemindersEnabled, isTrue);
      expect(settings.billReminderLeadDays, 1);
    },
  );

  test('updateSettings patches only the given fields', () async {
    db = openTestDatabase();

    await db.settingsRepository.updateSettings(
      const SettingsCompanion(
        displayName: Value('Aarav'),
        currencyCode: Value('USD'),
      ),
    );

    final settings = await db.settingsRepository.getSettings();
    expect(settings.displayName, 'Aarav');
    expect(settings.currencyCode, 'USD');
    expect(settings.monthStartDay, 1); // untouched
    expect(settings.onboardingComplete, isFalse); // untouched
  });

  test('watchSettings emits again after an update', () async {
    db = openTestDatabase();

    final emissions = <bool>[];
    final subscription = db.settingsRepository.watchSettings().listen(
      (row) => emissions.add(row.onboardingComplete),
    );

    await pumpEventQueue();
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(onboardingComplete: Value(true)),
    );
    await pumpEventQueue();

    expect(emissions, [false, true]);
    await subscription.cancel();
  });

  test(
    'ensureDefaultRow is idempotent and never overwrites an existing row',
    () async {
      db = openTestDatabase();
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(displayName: Value('Aarav')),
      );

      final row = await db.settingsRepository.ensureDefaultRow();

      expect(row.displayName, 'Aarav');
      expect(await db.settingsRepository.getSettings(), row);
    },
  );

  test(
    'completeOnboarding-shaped update sets name, currency and the flag together',
    () async {
      db = openTestDatabase();

      await db.settingsRepository.updateSettings(
        const SettingsCompanion(
          displayName: Value('Meera'),
          currencyCode: Value('EUR'),
          onboardingComplete: Value(true),
        ),
      );

      final settings = await db.settingsRepository.getSettings();
      expect(settings.displayName, 'Meera');
      expect(settings.currencyCode, 'EUR');
      expect(settings.onboardingComplete, isTrue);
    },
  );

  test('updateSettings patches the notification toggle columns', () async {
    db = openTestDatabase();

    await db.settingsRepository.updateSettings(
      const SettingsCompanion(
        budgetAlertsEnabled: Value(false),
        billRemindersEnabled: Value(false),
        billReminderLeadDays: Value(3),
      ),
    );

    final settings = await db.settingsRepository.getSettings();
    expect(settings.budgetAlertsEnabled, isFalse);
    expect(settings.billRemindersEnabled, isFalse);
    expect(settings.billReminderLeadDays, 3);
  });
}
