// A database that cannot be opened: the app says so and offers Retry,
// instead of spinning for ever.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/main.dart';
import 'package:stax/services/backup/snapshot_store.dart';
import 'package:stax/ui/screens/onboarding/onboarding_screen.dart';
import 'package:stax/ui/screens/startup/database_error_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'memory_snapshot_store.dart';
import 'test_utils.dart';

/// What sqlite reports for a damaged file. Its toString carries a statement
/// and a value (an invented one), the way a real database exception can.
class _CorruptDatabase implements Exception {
  final message = 'file is not a database';

  @override
  String toString() =>
      'SqliteException(26): $message\n'
      '  Causing statement: SELECT * FROM transactions WHERE payee = ?, '
      'parameters: Example Payee';
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const retryKey = ValueKey('db-error-retry-btn');

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<SnapshotStore?> Function()? openSnapshots,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: DatabaseErrorScreen(
          error: _CorruptDatabase(),
          onRetry: () async {},
          openSnapshots: openSnapshots ?? () async => null,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgetsThenUnmount('the app shows the error screen, not a spinner, and '
      'Retry opens a new connection', (tester) async {
    var opens = 0;
    AppDatabase open() => ++opens <= 2
        ? AppDatabase(
            executor: LazyDatabase(() async => throw _CorruptDatabase()),
          )
        : AppDatabase(executor: NativeDatabase.memory(), seedOnCreate: false);

    await tester.pumpWidget(
      StaxRoot(initial: await bootDatabase(open), openDatabase: open),
    );
    await settle(tester);

    expect(find.text('Stax could not open your data'), findsOneWidget);
    expect(find.textContaining('Nothing has been deleted'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // Still broken: the screen stays, with Retry usable again.
    await tester.tap(find.byKey(retryKey));
    await settle(tester);
    expect(opens, 2);
    expect(find.byType(DatabaseErrorScreen), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(retryKey)).onPressed,
      isNotNull,
    );

    // Readable now: the app starts as normal.
    await tester.tap(find.byKey(retryKey));
    await settle(tester);
    expect(opens, 3);
    expect(find.byType(DatabaseErrorScreen), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  testWidgets('Copy details gives the error class and message, no data', (
    tester,
  ) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pumpScreen(tester);
    await tester.tap(find.byKey(const ValueKey('db-error-copy-details-btn')));
    await tester.pump();

    expect(
      clipboard,
      'Stax could not open its database\n'
      'Error: _CorruptDatabase\n'
      'Message: file is not a database',
    );
    await tester.pump(const Duration(seconds: 6));

    // No message field: the first line only, cut short.
    final multi = databaseErrorDetails(Exception('disk error\nrow: 4500 Cafe'));
    expect(multi, isNot(contains('Cafe')));
    final long = databaseErrorDetails(StateError('x' * 500));
    expect(long.split('\n').last.length, lessThan(220));
  });

  testWidgets('lists the two newest safety copies, and nothing destructive', (
    tester,
  ) async {
    final store = MemorySnapshotStore();
    for (final name in [
      'pre-restore-20261101-090000-000.json',
      'pre-restore-20261128-154502-123.json',
      'pre-restore-20261115-120000-000.json',
      'notes.txt',
    ]) {
      await store.write(name, '{}');
    }
    await pumpScreen(tester, openSnapshots: () async => store);
    await tester.pump();

    expect(find.textContaining('pre-restore-20261128'), findsOneWidget);
    expect(find.textContaining('pre-restore-20261115'), findsOneWidget);
    expect(find.textContaining('20261101'), findsNothing);
    expect(find.textContaining('notes.txt'), findsNothing);

    // Two buttons, Retry and Copy details: no erase, reset or delete.
    final labels = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data);
    expect(labels, ['Retry', 'Copy details']);

    // A store that cannot be opened: no list, the buttons still work.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpScreen(tester, openSnapshots: () async => throw StateError('x'));
    await tester.pump();
    expect(find.text('Safety copies on this phone'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });
}
