import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/local/app_database.dart';
import '../../../services/csv_export_service.dart';
import '../../../services/csv_import_service.dart';
import '../../../services/erase_service.dart';
import '../../../state/backup_providers.dart';
import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/platform_support.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../../utils/app_info.dart';
import '../../theme/app_theme.dart';
import '../../theme/type.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/currency_picker_sheet.dart';
import '../../widgets/pressable_scale.dart';
import '../profile/profile_screen.dart';
import 'auto_capture_screen.dart';
import 'backup_flow.dart';
import 'categories_screen.dart';
import 'monthly_report_sheet.dart';
import 'recurring_entries_screen.dart';
import 'tags_screen.dart';
import '../../theme/motion.dart';
import '../../../utils/sms_capture_switch.dart';

/// Settings: a Profile entry, currency + month-start pickers, a working
/// System/Light/Dark theme toggle, a Categories entry, Export/Backup
/// stubs, a Recurring entries entry, and a minimal privacy footer line
/// (not a banner - see the wireframe caption).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final settings = ref.watch(settingsProvider).value;
    final currency = ref.watch(activeCurrencyProvider);
    final recurringAsync = ref.watch(recurringRulesProvider);
    final activeRecurring = recurringAsync.value?.where((r) => r.active).length;
    final displayName = settings?.displayName?.trim();
    final budgetAlertsEnabled = settings?.budgetAlertsEnabled ?? true;
    final billRemindersEnabled = settings?.billRemindersEnabled ?? true;
    final billReminderLeadDays = settings?.billReminderLeadDays ?? 1;
    // What Android says, not what the switches were last set to.
    final notificationsAllowed =
        ref.watch(notificationsAllowedProvider).value ?? true;
    final calculatorPad = ref.watch(calculatorPadProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _SettingsGroup(
              header: 'Preferences',
              children: [
                _SettingsTile(
                  icon: Icons.person_outline,
                  label: 'Profile',
                  value: (displayName == null || displayName.isEmpty)
                      ? 'Add your name'
                      : displayName,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ProfileScreen()),
                  ),
                ),
                _SettingsTile(
                  icon: Icons.currency_exchange_rounded,
                  label: 'Currency',
                  value: '${currency.symbol} ${currency.code}',
                  onTap: () => _pickCurrency(context, ref, currency.code),
                ),
                _SettingsTile(
                  icon: Icons.brightness_6_outlined,
                  label: 'Theme',
                  value: _themeLabel(themeMode),
                  onTap: () => _showThemeSheet(context, ref, themeMode),
                ),
                _SettingsSwitchTile(
                  key: const ValueKey('settings-calculator-pad-switch'),
                  icon: Icons.calculate_outlined,
                  label: 'Calculator keys',
                  caption: calculatorPad
                      ? 'Add sums like 120+45 on the amount pad'
                      : 'Basic numpad: digits only',
                  value: calculatorPad,
                  onChanged: (enabled) => ref
                      .read(settingsControllerProvider)
                      .updateCalculatorPad(enabled),
                ),
                _SettingsTile(
                  icon: Icons.category_outlined,
                  label: 'Categories',
                  value: '',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CategoriesScreen()),
                  ),
                ),
                _SettingsTile(
                  key: const ValueKey('settings-tags'),
                  icon: Icons.sell_outlined,
                  label: 'Tags',
                  value: '',
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: (_) => const TagsScreen())),
                ),
                _SettingsTile(
                  icon: Icons.autorenew_rounded,
                  label: 'Recurring entries',
                  value: activeRecurring == null
                      ? ''
                      : '$activeRecurring active',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const RecurringEntriesScreen(),
                    ),
                  ),
                ),
              ],
            ),
            _SettingsGroup(
              header: 'Data',
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-export-csv'),
                  icon: Icons.ios_share_rounded,
                  label: 'Export CSV',
                  value: '',
                  onTap: () => _exportCsv(context, ref),
                ),
                _SettingsTile(
                  key: const ValueKey('settings-export-pdf-report'),
                  icon: Icons.picture_as_pdf_outlined,
                  label: 'Export monthly report (PDF)',
                  value: '',
                  onTap: () => _exportMonthlyReport(context),
                ),
                _SettingsTile(
                  key: const ValueKey('settings-import-csv'),
                  icon: Icons.file_download_outlined,
                  label: 'Import CSV',
                  value: '',
                  onTap: () => _importCsv(context, ref),
                ),
                _SettingsTile(
                  key: const ValueKey('settings-backup-restore'),
                  icon: Icons.restore_page_outlined,
                  label: 'Backup & restore',
                  value: '',
                  onTap: () => _showBackupSheet(context, ref),
                ),
                _SettingsTile(
                  key: const ValueKey('settings-erase-all-data'),
                  icon: Icons.delete_outline,
                  label: 'Erase all data',
                  value: '',
                  danger: true,
                  onTap: () => _eraseAllData(context, ref),
                ),
              ],
            ),
            _SettingsGroup(
              header: 'Reminders & alerts',
              children: [
                if (kSmsCapture && ref.watch(smsCaptureFeatureProvider))
                  _SettingsTile(
                    key: const ValueKey('settings-auto-capture'),
                    icon: Icons.sms_outlined,
                    label: 'Auto-capture',
                    value: !(settings?.smsCaptureEnabled ?? false)
                        ? 'Off'
                        : ref.watch(smsPermissionProvider).value == false
                        ? 'Needs permission'
                        : 'On',
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AutoCaptureScreen(),
                        ),
                      );
                      if (context.mounted) {
                        ref.invalidate(smsPermissionProvider);
                      }
                    },
                  ),
                if (ref.watch(notificationsSupportedProvider)) ...[
                  _SettingsSwitchTile(
                    key: const ValueKey('settings-budget-alerts-switch'),
                    icon: Icons.donut_large_outlined,
                    label: 'Budget alerts',
                    // Never On while Android is blocking notifications.
                    value: budgetAlertsEnabled && notificationsAllowed,
                    caption: notificationsAllowed ? null : _blockedCaption,
                    onChanged: (enabled) async {
                      if (!await _ensureNotificationsAllowed(context, ref)) {
                        return;
                      }
                      await ref
                          .read(settingsControllerProvider)
                          .updateBudgetAlertsEnabled(enabled);
                    },
                  ),
                  _SettingsSwitchTile(
                    key: const ValueKey('settings-bill-reminders-switch'),
                    icon: Icons.notifications_outlined,
                    label: 'Bill reminders',
                    value: billRemindersEnabled && notificationsAllowed,
                    caption: notificationsAllowed ? null : _blockedCaption,
                    onChanged: (enabled) async {
                      if (!await _ensureNotificationsAllowed(context, ref)) {
                        return;
                      }
                      await ref
                          .read(settingsControllerProvider)
                          .updateBillRemindersEnabled(enabled);
                    },
                  ),
                  if (billRemindersEnabled && notificationsAllowed)
                    _SettingsTile(
                      key: const ValueKey('settings-bill-reminder-lead-days'),
                      icon: Icons.schedule_outlined,
                      label: 'Remind me',
                      value: _leadDaysLabel(billReminderLeadDays),
                      onTap: () => _showLeadDaysSheet(
                        context,
                        ref,
                        billReminderLeadDays,
                      ),
                    ),
                ],
              ],
            ),
            _SettingsGroup(
              header: 'About',
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-privacy-policy-link'),
                  icon: Icons.privacy_tip_outlined,
                  label: 'Privacy policy',
                  value: '',
                  onTap: () => _openPrivacyPolicy(context, ref),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const _PrivacyFooter(),
          ],
        ),
      ),
    );
  }
}

/// Under an alert switch while Android is not showing Stax's notifications.
const _blockedCaption = 'Off: notifications are blocked for Stax';

/// True when Android will show notifications. Otherwise asks for the
/// permission once; if that does not grant it (Android stops asking after
/// two refusals) says where to allow it, and the switch stays off.
Future<bool> _ensureNotificationsAllowed(
  BuildContext context,
  WidgetRef ref,
) async {
  if (ref.read(notificationsAllowedProvider).value ?? true) return true;
  var granted = false;
  try {
    granted = await ref.read(notificationPermissionProvider).request();
  } catch (e) {
    debugPrint('_ensureNotificationsAllowed: failed (${e.runtimeType})');
  }
  ref.invalidate(notificationsAllowedProvider);
  if (!granted && context.mounted) {
    _toast(
      context,
      'Allow notifications for Stax in Android Settings > Apps > Stax > '
      'Notifications, then switch this on.',
    );
  }
  return granted;
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// What the Erase confirmation tells the user goes. Kept next to the code
/// that does it ([eraseEverything]); the privacy policy says the same.
const eraseAllDataMessage =
    'This deletes:\n'
    '• all transactions, budgets and recurring rules\n'
    '• receipt photos saved with entries\n'
    '• the safety copies kept from earlier restores\n\n'
    'Categories go back to the defaults and auto-capture rules are '
    'removed. Accounts, tags, savings goals and settings are kept. '
    'This cannot be undone.';

/// Confirms, then wipes every transaction/budget/recurring rule, the receipt
/// photos and the pre-restore safety copies, and resets categories to their
/// seed defaults via [eraseEverything] - accounts are left alone. Since the
/// dev seed in main.dart only ever runs behind kDebugMode, a release build
/// stays genuinely empty afterward.
Future<void> _eraseAllData(BuildContext context, WidgetRef ref) async {
  final confirmed = await showConfirmDialog(
    context,
    title: 'Erase all data?',
    message: eraseAllDataMessage,
    confirmLabel: 'Erase everything',
  );
  if (!confirmed) return;

  final filesErased = await eraseEverything(
    db: ref.read(databaseProvider),
    openReceipts: ref.read(receiptStoreProvider),
    openSnapshots: ref.read(snapshotStoreProvider),
  );
  // Erasing also turns SMS capture off (flag and native queue).
  await ref
      .read(settingsRepositoryProvider)
      .updateSettings(const SettingsCompanion(smsCaptureEnabled: Value(false)));
  // Native side also re-asserts from the flag on next start.
  if (kSmsCapture && ref.read(smsCaptureFeatureProvider)) {
    unawaited(
      ref
          .read(smsCaptureChannelProvider)
          .setEnabled(false)
          .catchError(
            (Object e) => debugPrint('_eraseAllData: setEnabled failed ($e)'),
          ),
    );
  }
  if (context.mounted) {
    _toast(
      context,
      filesErased
          ? 'All data erased'
          : 'Data erased, but some saved files could not be removed',
    );
  }
}

String _themeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => 'System',
  ThemeMode.light => 'Light',
  ThemeMode.dark => 'Dark',
};

void _showThemeSheet(BuildContext context, WidgetRef ref, ThemeMode current) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      Widget tile(ThemeMode mode, IconData icon, String label) {
        return ListTile(
          leading: Icon(icon, color: colors.ink2),
          title: Text(label),
          trailing: current == mode
              ? Icon(Icons.check, color: colors.brand)
              : null,
          onTap: () {
            Haptics.selection();
            ref.read(themeModeProvider.notifier).set(mode);
            Navigator.of(sheetContext).pop();
          },
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Theme',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
              ),
            ),
            tile(ThemeMode.system, Icons.brightness_auto_outlined, 'System'),
            tile(ThemeMode.light, Icons.light_mode_outlined, 'Light'),
            tile(ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
          ],
        ),
      );
    },
  );
}

Future<void> _pickCurrency(
  BuildContext context,
  WidgetRef ref,
  String currentCode,
) async {
  final picked = await showCurrencyPickerSheet(
    context,
    selectedCode: currentCode,
  );
  if (picked == null) return;
  await ref.read(settingsControllerProvider).updateCurrencyCode(picked.code);
}

String _leadDaysLabel(int days) {
  if (days <= 0) return 'On the day';
  return '$days day${days == 1 ? '' : 's'} before';
}

/// Reuses [_DayChip] (already built for the month-start picker above) for a
/// 0-7 day range - a bill reminder further than a week out isn't much of a
/// heads-up, so the picker doesn't offer more than that.
void _showLeadDaysSheet(BuildContext context, WidgetRef ref, int current) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
              child: Text(
                'Remind me before a bill is due',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                "0 means the day it's due",
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.ink3,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var day = 0; day <= 7; day++)
                    _DayChip(
                      day: day,
                      selected: day == current,
                      onTap: () {
                        ref
                            .read(settingsControllerProvider)
                            .updateBillReminderLeadDays(day);
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _DayChip extends StatelessWidget {
  final int day;
  final bool selected;
  final VoidCallback onTap;

  const _DayChip({
    required this.day,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.brand : colors.card2,
          shape: BoxShape.circle,
        ),
        child: Text(
          '$day',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? colors.brandOn : colors.ink2,
          ),
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  final String header;
  final List<Widget> children;

  const _SettingsGroup({required this.header, required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              header,
              style: AppType.caption.copyWith(color: colors.ink3),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.line2),
            ),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.line2),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  /// Styles this row as a destructive action (red icon/label) - used for
  /// "Erase all data" so it reads as a warning, not just another setting.
  final bool danger;

  const _SettingsTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labelColor = danger ? colors.crit : colors.ink;
    final iconBg = danger ? colors.critSoft : colors.card2;
    final iconColor = danger ? colors.crit : colors.ink2;
    return PressableScale(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: labelColor,
                  ),
                ),
              ),
              if (value.isNotEmpty) ...[
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.ink3,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Icon(Icons.chevron_right, size: 16, color: colors.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

/// Same icon-bubble-plus-label layout as [_SettingsTile], with a [Switch]
/// in place of the value text/chevron - for a preference that toggles
/// right here instead of drilling into a picker.
class _SettingsSwitchTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// A line under the label saying what the current state does.
  final String? caption;

  const _SettingsSwitchTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: colors.card2,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: colors.ink2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
                if (caption != null)
                  Text(
                    caption!,
                    style: AppType.caption.copyWith(color: colors.ink3),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: (enabled) {
              Haptics.selection();
              onChanged(enabled);
            },
          ),
        ],
      ),
    );
  }
}

/// Opens a link in the user's browser; false when nothing could open it.
/// Replaceable in tests (url_launcher is a platform channel).
final linkOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Settings > About > Privacy policy: hands [kPrivacyPolicyUrl] to the
/// browser. If no browser takes it, the address is shown so it can be typed.
Future<void> _openPrivacyPolicy(BuildContext context, WidgetRef ref) async {
  var opened = false;
  try {
    opened = await ref.read(linkOpenerProvider)(Uri.parse(kPrivacyPolicyUrl));
  } catch (e) {
    debugPrint('_openPrivacyPolicy: launch failed (${e.runtimeType})');
  }
  if (!opened && context.mounted) {
    _toast(
      context,
      'Could not open a browser. The policy is at $kPrivacyPolicyUrl',
    );
  }
}

Future<void> _openCreatorProfile() => launchUrl(
  Uri.parse('https://github.com/Priyans-hu'),
  mode: LaunchMode.externalApplication,
);

class _PrivacyFooter extends ConsumerWidget {
  const _PrivacyFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final mutedStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: colors.ink3,
    );
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 13, color: colors.ink3),
            const SizedBox(width: 6),
            Text(ref.watch(privacyTaglineProvider), style: mutedStyle),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Stax v$kAppVersion · created by ', style: mutedStyle),
            GestureDetector(
              onTap: _openCreatorProfile,
              child: Text(
                'Priyans-hu',
                style: mutedStyle.copyWith(
                  color: colors.brand,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// --- Export CSV / Backup & restore (Settings > Data) ---

/// Shares a CSV of every transaction, or a friendly toast if there's
/// nothing to export yet rather than sharing a header-only file.
Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
  final transactionRepository = ref.read(transactionRepositoryProvider);
  final hasAny = (await transactionRepository.getAll()).isNotEmpty;
  if (!hasAny) {
    if (context.mounted) _toast(context, 'No transactions to export yet');
    return;
  }

  try {
    await const CsvExportService().shareCsv(
      transactionRepository: transactionRepository,
      categoryRepository: ref.read(categoryRepositoryProvider),
      accountRepository: ref.read(accountRepositoryProvider),
    );
  } catch (e) {
    if (context.mounted) _toast(context, 'Export failed: $e');
  }
}

/// Opens the month-picker + include-transactions sheet for the analytics
/// PDF report - see monthly_report_sheet.dart for the actual generate flow.
void _exportMonthlyReport(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const MonthlyReportSheet(),
  );
}

void _showBackupSheet(BuildContext context, WidgetRef ref) {
  final smsCapture = kSmsCapture && ref.read(smsCaptureFeatureProvider);
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      Widget tile(
        Key key,
        IconData icon,
        String label,
        String subtitle,
        VoidCallback onTap,
      ) {
        return ListTile(
          key: key,
          leading: Icon(icon, color: colors.ink2),
          title: Text(label),
          subtitle: Text(subtitle),
          onTap: () {
            Navigator.of(sheetContext).pop();
            onTap();
          },
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Backup & restore',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'A backup holds your transactions, budgets, goals, '
                  'categories, tags, recurring rules and settings.'
                  '${kSmsCapture && smsCapture ? ' SMS text is never included.' : ''}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.ink3,
                  ),
                ),
              ),
            ),
            tile(
              const ValueKey('backup-sheet-backup-now'),
              Icons.save_alt_rounded,
              'Back up now',
              'Share a full copy of your data as a JSON file',
              () => runBackupNow(context, ref),
            ),
            tile(
              const ValueKey('backup-sheet-restore-backup'),
              Icons.settings_backup_restore_rounded,
              'Restore from backup',
              'Replaces everything on this phone with a backup file',
              () => runRestoreFromBackup(context, ref),
            ),
            tile(
              const ValueKey('backup-sheet-restore-csv'),
              Icons.file_upload_outlined,
              'Restore from CSV',
              'Adds transactions from a CSV file and keeps what you have',
              () => _importCsv(context, ref),
            ),
          ],
        ),
      );
    },
  );
}

/// Picks a .csv, imports it, then shows a summary dialog - the picker
/// returns null (silently, no toast) if the user cancels.
Future<void> _importCsv(BuildContext context, WidgetRef ref) async {
  CsvImportSummary? summary;
  try {
    summary = await const CsvImportService().pickAndImportCsv(
      transactionRepository: ref.read(transactionRepositoryProvider),
      categoryRepository: ref.read(categoryRepositoryProvider),
      accountRepository: ref.read(accountRepositoryProvider),
      database: ref.read(databaseProvider),
    );
  } catch (e) {
    if (context.mounted) _toast(context, 'Import failed: $e');
    return;
  }
  if (summary == null || !context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Import complete'),
      content: Text(_importSummaryMessage(summary!)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

String _importSummaryMessage(CsvImportSummary summary) => summary.describe();
