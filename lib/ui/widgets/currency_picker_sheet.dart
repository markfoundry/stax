import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/currency.dart';
import '../theme/motion.dart';

/// Bottom sheet listing [supportedCurrencies]; resolves to the tapped
/// [Currency], or null if dismissed without picking one. Shared by
/// onboarding, Settings and Profile so there's one currency-picking UI.
/// Height-capped and scrollable - the list doesn't fit a single screen on
/// every device.
Future<Currency?> showCurrencyPickerSheet(
  BuildContext context, {
  required String selectedCode,
}) {
  return showModalBottomSheet<Currency>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  'Currency',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final currency in supportedCurrencies)
                      ListTile(
                        leading: SizedBox(
                          width: 40,
                          // Scales down rather than clips, so a 3-letter
                          // symbol like "AED" fits whatever the text scale.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              currency.symbol,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.ink2,
                              ),
                            ),
                          ),
                        ),
                        title: Text(currency.name),
                        subtitle: Text(currency.code),
                        trailing: currency.code == selectedCode
                            ? Icon(Icons.check, color: colors.brand)
                            : null,
                        onTap: () {
                          Haptics.selection();
                          Navigator.of(sheetContext).pop(currency);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
