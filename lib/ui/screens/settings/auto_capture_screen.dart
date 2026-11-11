import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../services/capture/history_import.dart';
import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../utils/formatters.dart';
import '../pending/pending_screen.dart';
import 'merchant_rules_screen.dart';

const disclosureText =
    'Reads only SMS from bank sender IDs like AX-HDFCBK, never 10-digit '
    'contact numbers, and only after you turn this on. Stax holds the message '
    'text on this phone only until it reads out the amount, usually the next '
    'time you open Stax, then deletes it. It keeps amount, type, merchant, '
    'account last-4 and time. Turning this off deletes any held text. Nothing '
    'leaves the phone.';

/// Shown only in the enable sheet, before Android's own prompt.
const permissionPrepText = [
  'Android will ask to let Stax "send and view SMS". That is Android\'s name '
      'for the SMS group: Stax cannot send messages.',
  'If Android blocks it, open App info, tap the three dots, then Allow '
      'restricted settings.',
];

const importText =
    'Stax will ask to read your messages now, and reads only service '
    'messages from sender IDs with letters (like AX-HDFCBK), never chats.';

const _restrictedHint =
    'Sideloaded on Android 13+? In App info, tap the three dots, then Allow '
    'restricted settings.';

/// Settings > Auto-capture: opt-in disclosure, permission-gated switch, a
/// status line (icon plus words for every state) and the 90-day import.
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
  bool _importing = false;
  HistoryImportOutcome? _imported;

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
        setState(() => _imported = null);
        await _setFlag(false);
        return;
      }
      final agreed = await _ask(
        keyPrefix: 'auto-capture-disclosure',
        title: 'Before you turn this on',
        text: disclosureText,
        notes: permissionPrepText,
        agree: 'Agree and continue',
      );
      if (!agreed || !mounted) return;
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
        if (!granted) _imported = null;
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

  // The explicit consent: Android grants READ_SMS silently once
  // RECEIVE_SMS is held, so its own prompt may never show.
  Future<void> _import() async {
    if (_busy || _importing) return;
    final agreed = await _ask(
      keyPrefix: 'auto-capture-import-confirm',
      title: 'Read the last 90 days?',
      text: importText,
      agree: 'Import',
    );
    if (!agreed || !mounted) return;
    setState(() {
      _importing = true;
      _imported = null;
    });
    final outcome = await importSmsHistory(
      channel: ref.read(smsCaptureChannelProvider),
      service: ref.read(captureServiceProvider),
    );
    outcome.problem == null ? Haptics.success() : Haptics.warning();
    if (!mounted) return;
    setState(() {
      _importing = false;
      _imported = outcome;
      if (outcome.problem == HistoryImportProblem.denied) _denied = true;
    });
  }

  /// Bottom sheet that explains before anything is read; true on agree.
  Future<bool> _ask({
    required String keyPrefix,
    required String title,
    required String text,
    required String agree,
    List<String> notes = const [],
  }) async {
    final agreed = await showModalBottomSheet<bool>(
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
                        title,
                        style: AppType.section.copyWith(color: colors.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(text, style: AppType.body.copyWith(color: colors.ink2)),
                for (final note in notes) ...[
                  const SizedBox(height: 8),
                  Text(
                    note,
                    style: AppType.secondary.copyWith(color: colors.ink2),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  key: ValueKey('$keyPrefix-agree-btn'),
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: colors.brand,
                    foregroundColor: colors.brandOn,
                  ),
                  child: Text(agree),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: ValueKey('$keyPrefix-cancel-btn'),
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
    return agreed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final channel = ref.watch(smsCaptureChannelProvider);
    final settings = ref.watch(settingsProvider).value;
    final enabled = settings?.smsCaptureEnabled ?? false;
    final waiting = ref.watch(pendingCountProvider).value ?? 0;
    final supported = channel.isSupported;
    final noPermission =
        supported && (_denied || (enabled && _hasPermission == false));
    final (IconData icon, String status, Color tone) = !supported
        ? (
            Icons.phone_android_outlined,
            'Available on Android only',
            colors.ink3,
          )
        : noPermission
        ? (
            Icons.error_outline,
            enabled ? 'On, but SMS permission is off' : 'SMS permission is off',
            colors.warn,
          )
        : enabled
        ? (Icons.check_circle_outline, 'On, $waiting waiting', colors.goodInk)
        : (Icons.pause_circle_outline, 'Off', colors.ink3);

    return Scaffold(
      appBar: AppBar(title: const Text('Auto-capture')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _Card(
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
                    onChanged: supported && !_busy && !_importing
                        ? _toggle
                        : null,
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
                  if (noPermission)
                    Padding(
                      key: const ValueKey('auto-capture-denied'),
                      padding: const EdgeInsets.fromLTRB(42, 0, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _restrictedHint,
                            style: AppType.caption.copyWith(color: colors.ink2),
                          ),
                          TextButton(
                            key: const ValueKey(
                              'auto-capture-open-settings-btn',
                            ),
                            onPressed: () =>
                                channel.openAppSettings().catchError(
                                  (Object e) => debugPrint(
                                    'AutoCaptureScreen.openAppSettings: $e',
                                  ),
                                ),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: EdgeInsets.zero,
                              foregroundColor: colors.ink,
                            ),
                            child: const Text('Open app settings'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (supported) ...[
              const SizedBox(height: 16),
              _ImportCard(
                captureOn: enabled,
                noPermission: noPermission,
                importing: _importing,
                importedAt: settings?.smsHistoryImportedAt,
                outcome: _imported,
                onImport: enabled && !noPermission && !_busy && !_importing
                    ? _import
                    : null,
              ),
              const SizedBox(height: 16),
              _Card(
                child: ListTile(
                  key: const ValueKey('auto-capture-rules-tile'),
                  minTileHeight: 56,
                  leading: Icon(Icons.rule_outlined, color: colors.ink2),
                  title: Text(
                    'Merchant rules',
                    style: AppType.body.copyWith(color: colors.ink),
                  ),
                  subtitle: Text(
                    'Auto-add or always skip, per merchant',
                    style: AppType.caption.copyWith(color: colors.ink2),
                  ),
                  trailing: Icon(Icons.chevron_right, color: colors.ink3),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const MerchantRulesScreen(),
                    ),
                  ),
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

/// "Import last 90 days": one-sentence explanation, the action (enabled
/// only while capture is on) and the last run's result.
class _ImportCard extends StatelessWidget {
  const _ImportCard({
    required this.captureOn,
    required this.noPermission,
    required this.importing,
    required this.importedAt,
    required this.outcome,
    required this.onImport,
  });

  final bool captureOn;
  final bool noPermission;
  final bool importing;
  final DateTime? importedAt;
  final HistoryImportOutcome? outcome;
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final at = importedAt;
    final hint = importing
        ? null
        : noPermission
        ? 'Needs SMS permission'
        : !captureOn
        ? 'Turn on Capture bank SMS first'
        : at != null
        ? 'Last import: ${formatDayLabel(at)}'
        : null;
    return _Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Import last 90 days',
            style: AppType.headline.copyWith(color: colors.ink),
          ),
          const SizedBox(height: 4),
          Text(
            importText,
            style: AppType.secondary.copyWith(color: colors.ink2),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const ValueKey('auto-capture-import-btn'),
            onPressed: onImport,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              backgroundColor: colors.brandSoft,
              foregroundColor: colors.ink,
            ),
            icon: importing && !Motion.reduce(context)
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(importing ? Icons.hourglass_top : Icons.history),
            label: Text(
              importing
                  ? 'Importing...'
                  : at == null
                  ? 'Import now'
                  : 'Import again',
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 8),
            Text(
              hint,
              key: const ValueKey('auto-capture-import-hint'),
              style: AppType.caption.copyWith(color: colors.ink2),
            ),
          ],
          if (outcome case final outcome? when !noPermission) ...[
            const SizedBox(height: 12),
            _ImportResult(outcome),
          ],
        ],
      ),
    );
  }
}

class _ImportResult extends StatelessWidget {
  const _ImportResult(this.outcome);

  final HistoryImportOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final result = outcome.result;
    final pending = result?.pending ?? 0;
    final duplicates = result?.duplicates ?? 0;
    final (IconData icon, Color tone, String text) = switch (outcome.problem) {
      HistoryImportProblem.denied => (
        Icons.block_rounded,
        colors.warn,
        'Needs SMS permission',
      ),
      HistoryImportProblem.busy => (
        Icons.error_outline,
        colors.warn,
        'Another permission prompt is open. Try again in a moment.',
      ),
      HistoryImportProblem.failed => (
        Icons.error_outline,
        colors.warn,
        'Could not read your messages. Try again.',
      ),
      null when outcome.found == 0 => (
        Icons.info_outline,
        colors.ink2,
        'No bank SMS found in the last 90 days.',
      ),
      null => (
        Icons.check_circle_outline,
        colors.goodInk,
        '$pending to review, $duplicates skipped as '
            '${duplicates == 1 ? 'duplicate' : 'duplicates'}',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Announced by TalkBack when it appears (WCAG 4.1.3).
        Semantics(
          container: true,
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: tone),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  key: const ValueKey('auto-capture-import-result'),
                  style: AppType.secondary.copyWith(color: colors.ink),
                ),
              ),
            ],
          ),
        ),
        if (pending > 0) ...[
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('auto-capture-import-review-btn'),
              onPressed: () => openPendingScreen(context),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.brand,
              ),
              child: const Text('Review now'),
            ),
          ),
        ],
      ],
    );
  }
}

/// Settings card surface shared by the sections on this screen.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = EdgeInsets.zero});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.line2),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
