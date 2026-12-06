import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/capture_providers.dart';
import '../../../state/settings_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/currency_picker_sheet.dart';
import '../../widgets/pressable_scale.dart';
import '../settings/settings_screen.dart';

/// Reached from Home's avatar (and Settings' "Profile" row): edit the
/// stored display name or currency, or drop into full Settings for
/// everything else (theme, month start, categories, ...).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final settings = ref.watch(settingsProvider).value;
    final currency = ref.watch(activeCurrencyProvider);
    final name = settings?.displayName?.trim() ?? '';
    final initial = avatarInitial(name);

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _ProfileCard(
              initial: initial,
              name: name,
              onEditName: () => _editName(context, ref, name),
            ),
            const SizedBox(height: 18),
            _ProfileGroup(
              children: [
                _ProfileTile(
                  key: const ValueKey('profile-name-tile'),
                  icon: Icons.badge_outlined,
                  label: 'Name',
                  value: name.isEmpty ? 'Add your name' : name,
                  onTap: () => _editName(context, ref, name),
                ),
                _ProfileTile(
                  key: const ValueKey('profile-currency-tile'),
                  icon: Icons.currency_exchange_rounded,
                  label: 'Currency',
                  value: '${currency.symbol} ${currency.code}',
                  onTap: () => _editCurrency(context, ref, currency.code),
                ),
                _ProfileTile(
                  icon: Icons.tune_rounded,
                  label: 'All settings',
                  value: '',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                ref.watch(privacyTaglineProvider),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.ink3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _editName(
  BuildContext context,
  WidgetRef ref,
  String current,
) async {
  final name = await _showNameEditSheet(context, current);
  if (name == null) return;
  await ref
      .read(settingsControllerProvider)
      .updateDisplayName(name.isEmpty ? null : name);
}

Future<void> _editCurrency(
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

Future<String?> _showNameEditSheet(BuildContext context, String initialName) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _NameEditSheet(initialName: initialName),
  );
}

class _ProfileCard extends StatelessWidget {
  final String? initial;
  final String name;
  final VoidCallback onEditName;

  const _ProfileCard({
    required this.initial,
    required this.name,
    required this.onEditName,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.line2),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 40,
            backgroundColor: colors.brand,
            child: initial == null
                ? Icon(Icons.person, size: 34, color: colors.brandOn)
                : Text(
                    initial!,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: colors.brandOn,
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          PressableScale(
            child: InkWell(
              key: const ValueKey('profile-edit-name'),
              borderRadius: BorderRadius.circular(10),
              onTap: onEditName,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        name.isEmpty ? 'Add your name' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Icon(Icons.edit_outlined, size: 15, color: colors.ink3),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileGroup extends StatelessWidget {
  final List<Widget> children;

  const _ProfileGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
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
    );
  }
}

class _ProfileTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  const _ProfileTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
                  color: colors.card2,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: colors.ink2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
              ),
              if (value.isNotEmpty) ...[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.45,
                  ),
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.ink3,
                    ),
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

class _NameEditSheet extends StatefulWidget {
  final String initialName;

  const _NameEditSheet({required this.initialName});

  @override
  State<_NameEditSheet> createState() => _NameEditSheetState();
}

class _NameEditSheetState extends State<_NameEditSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your name',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('profile-name-field'),
                controller: _controller,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
                maxLength: displayNameMaxLength,
                decoration: const InputDecoration(
                  hintText: 'e.g. Aarav',
                  counterText: '',
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 18),
              PressableScale(
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: colors.brand,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      key: const ValueKey('profile-name-save-btn'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: _submit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Center(
                          child: Text(
                            'Save',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.brandOn,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
