// The web build warns, persistently, when the browser gave the database only
// in-memory storage (connection/web.dart flips storageIsVolatile).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/connection/storage_status.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/storage_warning_banner.dart';

void main() {
  tearDown(() => storageIsVolatile.value = false);

  Future<void> pumpBanner(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: const Scaffold(bottomNavigationBar: StorageWarningBanner()),
    ),
  );

  testWidgets('shows nothing while storage is durable', (tester) async {
    await pumpBanner(tester);

    expect(find.byKey(const ValueKey('storage-warning-banner')), findsNothing);
    expect(find.textContaining('not being saved'), findsNothing);
  });

  testWidgets('warns once storage turns out to be in-memory', (tester) async {
    await pumpBanner(tester);

    storageIsVolatile.value = true;
    await tester.pump();

    expect(
      find.byKey(const ValueKey('storage-warning-banner')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Your data is not being saved in this browser'),
      findsOneWidget,
    );
  });

  testWidgets('is there from the first frame if storage is already volatile', (
    tester,
  ) async {
    storageIsVolatile.value = true;
    await pumpBanner(tester);

    expect(
      find.byKey(const ValueKey('storage-warning-banner')),
      findsOneWidget,
    );
  });
}
