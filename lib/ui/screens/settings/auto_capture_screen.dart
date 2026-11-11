import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';

const disclosureText =
    'Reads only SMS from bank-style sender IDs like AX-HDFCBK, only after you '
    'turn this on. Keeps amount, type, merchant, account last-4 and time. The '
    'SMS text is never saved: it is deleted once Stax has read it. Nothing '
    'leaves the phone. '
    'Never reads 10-digit contact numbers.';

/// Settings > Auto-capture: opt-in disclosure, permission-gated switch and
/// a status line (icon plus words for every state).
class AutoCaptureScreen extends ConsumerStatefulWidget {
  const AutoCaptureScreen({super.key});

  @override
  ConsumerState<AutoCaptureScreen> createState() => _AutoCaptureScreenState();
}

class _AutoCaptureScreenState extends ConsumerState<AutoCaptureScreen>
    with WidgetsBindingObserver {
  bool? _hasPermission;
  bool _denied = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from system settings: the user may have granted or revoked it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  Future<void> _checkPermission() async {
    final granted = await ref
        .read(smsCaptureChannelProvider)
        .hasReceivePermission();
    if (!mounted) return;
    setState(() {
      _hasPermission = granted;
      if (granted) _denied = false;
    });
  }

  Future<void> _setFlag(bool on) async {
    await ref
        .read(settingsRepositoryProvider)
        .updateSettings(SettingsCompanion(smsCaptureEnabled: Value(on)));
    await ref.read(smsCaptureChannelProvider).setEnabled(on);
  }

  Future<void> _toggle(bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!on) {
        Haptics.selection();
        await _setFlag(false);
        return;
      }
      final agreed = await _showDisclosure();
      if (agreed != true || !mounted) return;
      final channel = ref.read(smsCaptureChannelProvider);
      bool granted;
      try {
        granted = await channel.requestReceivePermission();
      } on PlatformException {
        granted = false;
      }
      if (!mounted) return;
      setState(() {
        _hasPermission = granted;
        _denied = !granted;
      });
      if (!granted) {
        Haptics.warning();
        return;
      }
      await _setFlag(true);
      Haptics.success();
      await ref.read(captureSyncProvider).sync();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _showDisclosure() => showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.lock_outline, size: 20, color: colors.ink2),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Before you turn this on',
                      style: AppType.section.copyWith(color: colors.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                disclosureText,
                style: AppType.body.copyWith(color: colors.ink2),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const ValueKey('auto-capture-disclosure-agree-btn'),
                onPressed: () => Navigator.of(sheetContext).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: colors.brand,
                  foregroundColor: colors.brandOn,
                ),
                child: const Text('Agree and continue'),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('auto-capture-disclosure-cancel-btn'),
                onPressed: () => Navigator.of(sheetContext).pop(false),
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: colors.ink,
                ),
                child: const Text('Not now'),
              ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final channel = ref.watch(smsCaptureChannelProvider);
    final enabled =
        ref.watch(settingsProvider).value?.smsCaptureEnabled ?? false;
    final waiting = ref.watch(pendingCountProvider).value ?? 0;
    final supported = channel.isSupported;
    final (IconData icon, String status, Color tone) = !supported
        ? (
            Icons.phone_android_outlined,
            'Available on Android only',
            colors.ink3,
          )
        : enabled && _hasPermission == false
        ? (Icons.error_outline, 'Needs permission', colors.warn)
        : enabled
        ? (Icons.check_circle_outline, 'On, $waiting waiting', colors.goodInk)
        : (Icons.pause_circle_outline, 'Off', colors.ink3);

    return Scaffold(
      appBar: AppBar(title: const Text('Auto-capture')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Material(
              color: colors.card,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                side: BorderSide(color: colors.line2),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('auto-capture-enable-switch'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: Text(
                      'Capture bank SMS',
                      style: AppType.headline.copyWith(color: colors.ink),
                    ),
                    subtitle: Text(
                      'Each one waits in To review until you add it',
                      style: AppType.caption.copyWith(color: colors.ink3),
                    ),
                    value: enabled,
                    activeThumbColor: colors.brand,
                    activeTrackColor: colors.brandSoft,
                    onChanged: supported && !_busy ? _toggle : null,
                  ),
                  Divider(height: 1, color: colors.line2),
                  Semantics(
                    label: 'Status: $status',
                    excludeSemantics: true,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(icon, size: 18, color: tone),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              status,
                              key: const ValueKey('auto-capture-status'),
                              style: AppType.secondary.copyWith(
                                color: colors.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_denied) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('auto-capture-denied'),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.warnSoft,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.block_rounded, size: 18, color: colors.warn),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Permission denied. Allow SMS in system settings; on '
                        'Android 13+ sideloaded apps may need Allow restricted '
                        'settings (App info > three dots).',
                        style: AppType.secondary.copyWith(color: colors.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 16, color: colors.ink3),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    disclosureText,
                    style: AppType.caption.copyWith(color: colors.ink3),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
