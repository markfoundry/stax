import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A themed yes/no confirmation dialog for destructive actions (delete a
/// transaction, erase all data, ...). Returns true only if the user tapped
/// the destructive [confirmLabel] action; dismissing the dialog any other
/// way (Cancel, tap-outside, back button) resolves to false.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
}) async {
  final colors = context.colors;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            confirmLabel,
            style: TextStyle(color: colors.crit, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}
