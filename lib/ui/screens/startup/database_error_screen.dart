import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/backup/snapshot_store.dart';
import '../../theme/app_theme.dart';

/// What "Copy details" puts on the clipboard: the error's class and its
/// message, nothing else. Never the query, its parameters or any row, so it
/// is safe to paste into a bug report. A database exception's `toString`
/// can carry the failing statement and its values, so only a `message`
/// field (or the first line, cut short) is used.
String databaseErrorDetails(Object error) {
  String? message;
  try {
    final dynamic e = error;
    final dynamic m = e.message;
    if (m is String) message = m;
  } catch (_) {
    // No message field.
  }
  message = (message ?? error.toString()).split('\n').first;
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (message.length > 200) message = '${message.substring(0, 200)}...';
  return 'Stax could not open its database\n'
      'Error: ${error.runtimeType}\n'
      'Message: $message';
}

/// Shown instead of the app when the database cannot be opened or read (a
/// damaged file, no free storage). It used to be an endless spinner.
///
/// Says what happened in plain words, offers Retry and "Copy details", and
/// lists where the newest in-app safety copies are. Deliberately offers
/// nothing destructive: no reset, no erase, no delete.
class DatabaseErrorScreen extends StatefulWidget {
  const DatabaseErrorScreen({
    super.key,
    required this.error,
    required this.onRetry,
    required this.openSnapshots,
  });

  final Object error;

  /// Opens the database again. The screen shows a spinner until it returns.
  final Future<void> Function() onRetry;

  /// Where the pre-restore safety copies live; may throw or return null.
  final Future<SnapshotStore?> Function() openSnapshots;

  @override
  State<DatabaseErrorScreen> createState() => _DatabaseErrorScreenState();
}

class _DatabaseErrorScreenState extends State<DatabaseErrorScreen> {
  var _retrying = false;
  List<String> _safetyCopies = const [];

  @override
  void initState() {
    super.initState();
    _findSafetyCopies();
  }

  Future<void> _findSafetyCopies() async {
    try {
      final store = await widget.openSnapshots();
      if (store == null) return;
      final paths = await newestSnapshotPaths(store);
      if (mounted) setState(() => _safetyCopies = paths);
    } catch (e) {
      debugPrint('DatabaseErrorScreen: no safety copies (${e.runtimeType})');
    }
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _copyDetails() async {
    await Clipboard.setData(
      ClipboardData(text: databaseErrorDetails(widget.error)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Details copied')));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final body = TextStyle(fontSize: 14.5, height: 1.4, color: colors.ink2);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 40, color: colors.crit),
                  const SizedBox(height: 16),
                  Text(
                    'Stax could not open your data',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'The file on this phone that holds your transactions '
                    'could not be read. Nothing has been deleted. This can '
                    'happen when the phone is out of storage or the file '
                    'was damaged.',
                    style: body,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Free up some storage and try again. Clearing the app\'s '
                    'storage or uninstalling would remove the file, so keep '
                    'Stax installed until this is sorted out.',
                    style: body,
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      FilledButton(
                        key: const ValueKey('db-error-retry-btn'),
                        onPressed: _retrying ? null : _retry,
                        child: _retrying
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Retry'),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton(
                        key: const ValueKey('db-error-copy-details-btn'),
                        onPressed: _copyDetails,
                        child: const Text('Copy details'),
                      ),
                    ],
                  ),
                  if (_safetyCopies.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    Text(
                      'Safety copies on this phone',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Stax saved these just before your last restores. '
                      'They hold your entries from that moment, without '
                      'receipt photos:',
                      style: body.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    for (final path in _safetyCopies)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: SelectableText(
                          path,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: colors.ink2,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
