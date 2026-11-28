import 'package:flutter/material.dart';

import '../../data/local/connection/storage_status.dart';
import '../theme/app_theme.dart';

/// Persistent warning shown only while [storageIsVolatile] is true: the
/// browser gave the app no durable storage, so nothing entered survives a
/// reload. Renders nothing otherwise.
class StorageWarningBanner extends StatelessWidget {
  const StorageWarningBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: storageIsVolatile,
      builder: (context, volatile, _) {
        if (!volatile) return const SizedBox.shrink();
        final colors = context.colors;
        return Material(
          key: const ValueKey('storage-warning-banner'),
          color: colors.critSoft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: colors.crit),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Your data is not being saved in this browser. '
                    'Reloading or closing this tab erases it.',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
