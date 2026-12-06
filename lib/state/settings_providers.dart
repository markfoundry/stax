import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/settings_repository.dart';

import '../ui/utils/currency.dart';
import 'database_providers.dart';

/// The single settings row, live - every screen that reads or edits a
/// preference (theme, currency, name, ...) watches this one stream rather
/// than hitting [SettingsRepository] directly.
///
/// No automatic retry: when this fails the database itself could not be
/// opened or read, and asking the same connection again in a loop only kept
/// the app on a loader. The error goes straight to the start-up screen,
/// whose Retry opens a new connection.
final settingsProvider = StreamProvider<AppSettings>(
  (ref) => ref.watch(settingsRepositoryProvider).watchSettings(),
  retry: (retryCount, error) => null,
);

/// The active currency, derived from [settingsProvider.currencyCode].
/// Defaults to [defaultCurrency] (INR) while settings are still loading, so
/// widgets can watch this instead of unwrapping an `AsyncValue` themselves.
final activeCurrencyProvider = Provider<Currency>((ref) {
  final settings = ref.watch(settingsProvider).value;
  return settings == null
      ? defaultCurrency
      : currencyForCode(settings.currencyCode);
});

/// Whether the Add pad shows the + - x / = keys (the default) or is a basic
/// numpad. True while settings are still loading, so the pad never flips.
final calculatorPadProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider).value?.calculatorPad ?? true,
);

/// Named write operations on the settings row, so screens never build a raw
/// [SettingsCompanion] themselves.
class SettingsController {
  SettingsController(this._repo);
  final SettingsRepository _repo;

  Future<void> updateDisplayName(String? name) =>
      _repo.updateSettings(SettingsCompanion(displayName: Value(name)));

  Future<void> updateCurrencyCode(String code) =>
      _repo.updateSettings(SettingsCompanion(currencyCode: Value(code)));

  Future<void> updateMonthStartDay(int day) =>
      _repo.updateSettings(SettingsCompanion(monthStartDay: Value(day)));

  Future<void> updateThemeMode(ThemeMode mode) => _repo.updateSettings(
    SettingsCompanion(themeMode: Value(_themeModeToDb(mode))),
  );

  Future<void> updateBudgetAlertsEnabled(bool enabled) => _repo.updateSettings(
    SettingsCompanion(budgetAlertsEnabled: Value(enabled)),
  );

  Future<void> updateCalculatorPad(bool enabled) =>
      _repo.updateSettings(SettingsCompanion(calculatorPad: Value(enabled)));

  Future<void> updateBillRemindersEnabled(bool enabled) => _repo.updateSettings(
    SettingsCompanion(billRemindersEnabled: Value(enabled)),
  );

  Future<void> updateBillReminderLeadDays(int days) => _repo.updateSettings(
    SettingsCompanion(billReminderLeadDays: Value(days)),
  );

  /// Called once, from the last step of onboarding.
  Future<void> completeOnboarding({
    required String? displayName,
    required String currencyCode,
  }) => _repo.updateSettings(
    SettingsCompanion(
      displayName: Value(displayName),
      currencyCode: Value(currencyCode),
      onboardingComplete: const Value(true),
    ),
  );
}

final settingsControllerProvider = Provider<SettingsController>(
  (ref) => SettingsController(ref.watch(settingsRepositoryProvider)),
);

/// The saved theme as read straight off the database in main() before
/// runApp, so the first frame already matches it. Only a seed for
/// [themeModeProvider] while [settingsProvider] loads; the row stays the
/// one source of truth.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.dark);

/// The saved theme, read once in main() to seed [initialThemeModeProvider].
Future<ThemeMode> readSavedThemeMode(AppDatabase db) async =>
    _themeModeFromDb((await db.settingsRepository.getSettings()).themeMode);

/// The user's light/dark/system preference, read by [StaxApp]'s
/// `MaterialApp.themeMode` and written from the Settings screen - backed by
/// the settings table (via [settingsProvider]/[SettingsController]) so it
/// survives a cold start instead of resetting to dark every launch.
class AppThemeMode extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final settings = ref.watch(settingsProvider).value;
    return settings == null
        ? ref.watch(initialThemeModeProvider)
        : _themeModeFromDb(settings.themeMode);
  }

  Future<void> set(ThemeMode mode) async {
    state = mode; // optimistic - settingsProvider confirms it once written.
    await ref.read(settingsControllerProvider).updateThemeMode(mode);
  }
}

final themeModeProvider = NotifierProvider<AppThemeMode, ThemeMode>(
  AppThemeMode.new,
);

ThemeMode _themeModeFromDb(String value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String _themeModeToDb(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};
