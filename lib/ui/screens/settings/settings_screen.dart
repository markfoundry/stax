import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/currency_picker_sheet.dart';
import '../../widgets/pressable_scale.dart';
import '../profile/profile_screen.dart';
import 'categories_screen.dart';
import 'recurring_entries_screen.dart';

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
    final monthStartDay = settings?.monthStartDay ?? 1;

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
                _SettingsTile(
                  icon: Icons.calendar_month_outlined,
                  label: 'Month start',
                  value: _ordinal(monthStartDay),
                  onTap: () =>
                      _showMonthStartSheet(context, ref, monthStartDay),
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
                  icon: Icons.ios_share_rounded,
                  label: 'Export CSV',
                  value: 'Soon',
                  onTap: () => _toast(context, 'CSV export is coming soon'),
                ),
                _SettingsTile(
                  icon: Icons.restore_page_outlined,
                  label: 'Backup & restore',
                  value: 'Soon',
                  onTap: () =>
                      _toast(context, 'Backup & restore is coming soon'),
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
            const SizedBox(height: 22),
            const _PrivacyFooter(),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Confirms, then wipes every transaction/budget/recurring rule and resets
/// categories to their seed defaults via [AppDatabase.eraseAllData] -
/// accounts are left alone. Since the dev seed in main.dart only ever runs
/// behind kDebugMode, a release build stays genuinely empty afterward.
Future<void> _eraseAllData(BuildContext context, WidgetRef ref) async {
  final confirmed = await showConfirmDialog(
    context,
    title: 'Erase all data?',
    message:
        'This deletes all transactions, budgets and recurring rules, and '
        'resets your categories back to the defaults. Accounts are kept. '
        'This cannot be undone.',
    confirmLabel: 'Erase everything',
  );
  if (!confirmed) return;

  await ref.read(databaseProvider).eraseAllData();
  if (context.mounted) {
    _toast(context, 'All data erased');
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

/// 1st-28th only - restricting to days every month actually has keeps the
/// picker simple and avoids "30th doesn't exist in February" edge cases.
/// Stored for later use; today's month boundaries (Analytics/Budgets/Home)
/// are still fixed to the calendar month regardless of this setting.
void _showMonthStartSheet(BuildContext context, WidgetRef ref, int current) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Month starts on',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var day = 1; day <= 28; day++)
                    _DayChip(
                      day: day,
                      selected: day == current,
                      onTap: () {
                        ref
                            .read(settingsControllerProvider)
                            .updateMonthStartDay(day);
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

String _ordinal(int day) {
  if (day >= 11 && day <= 13) return '${day}th';
  switch (day % 10) {
    case 1:
      return '${day}st';
    case 2:
      return '${day}nd';
    case 3:
      return '${day}rd';
    default:
      return '${day}th';
  }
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
              header.toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: colors.ink3,
              ),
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

class _PrivacyFooter extends StatelessWidget {
  const _PrivacyFooter();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 13, color: colors.ink3),
            const SizedBox(width: 6),
            Text(
              'On-device only · no SMS · no account · no ads',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.ink3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Stax v0.1 · made for you, not your data',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: colors.ink3,
          ),
        ),
      ],
    );
  }
}
