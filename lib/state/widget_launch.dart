import 'package:flutter/foundation.dart';

import '../data/local/enums.dart';

/// The last home-widget tap URI (e.g. `stax://add`), set from main() and
/// consumed (reset to null) by AppShell. A plain notifier keeps the
/// home_widget plugin out of the widget tree and its tests.
final widgetLaunchUri = ValueNotifier<Uri?>(null);

/// What a `stax://add` widget tap asks the Add screen to start from:
/// `stax://add` (the "+ Add" pill), `stax://add?kind=income` (Quick add's
/// "+ Income") and `stax://add?kind=expense&category=12` (a category chip).
class WidgetAddRequest {
  const WidgetAddRequest({required this.kind, this.categoryId});

  final TransactionType kind;
  final int? categoryId;

  /// The request in [uri], or null when it is not a `stax://add` one. An
  /// unknown `kind` means expense; a missing or non-positive `category` none.
  static WidgetAddRequest? fromUri(Uri uri) {
    if (uri.scheme != 'stax' || uri.host != 'add') return null;
    final id = int.tryParse(uri.queryParameters['category'] ?? '');
    return WidgetAddRequest(
      kind: uri.queryParameters['kind'] == 'income'
          ? TransactionType.income
          : TransactionType.expense,
      categoryId: id != null && id > 0 ? id : null,
    );
  }
}
