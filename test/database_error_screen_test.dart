// A database that cannot be opened: the app says so and offers Retry,
// instead of spinning for ever.

import 'dart:io';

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

/// What sqlite reports for a damaged file. Its toString carries a statement
/// and values, the way a real database exception can.
class _CorruptDatabase implements Exception {
  final message = 'file is not a database';

  @override
  String toString() =>
      'SqliteException(26): $message\n'
      '  Causing statement: SELECT * FROM transactions WHERE payee = ?, '
      'parameters: Dr Mehta Clinic';
}

/// A database whose file cannot be opened.
AppDatabase _unopenable() =>
    AppDatabase(executor: LazyDatabase(() async => throw _CorruptDatabase()));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  String? clipboard;
  setUp(() {
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('the app', () {
    testWidgets('shows the error screen, not a spinner, and Retry reopens', (
      tester,
    ) async {
      var opens = 0;
      late AppDatabase good;
      AppDatabase open() {
        opens++;
        if (opens <= 2) return _unopenable();
        return good = AppDatabase(
          executor: NativeDatabase.memory(),
          seedOnCreate: false,
        );
      }

      final boot = await bootDatabase(open);
      await tester.pumpWidget(StaxRoot(initial: boot, openDatabase: open));
      await settle(tester);

      expect(find.byType(DatabaseErrorScreen), findsOneWidget);
      expect(find.text('Stax could not open your data'), findsOneWidget);
      expect(find.textContaining('Nothing has been deleted'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);

      // Still broken: the screen stays, with its buttons usable again.
      await tester.tap(find.byKey(const ValueKey('db-error-retry-btn')));
      await settle(tester);
      expect(opens, 2);
      expect(find.byType(DatabaseErrorScreen), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('db-error-retry-btn')),
            )
            .onPressed,
        isNotNull,
      );

      // Readable now: the app starts as normal.
      await tester.tap(find.byKey(const ValueKey('db-error-retry-btn')));
      await settle(tester);
      expect(opens, 3);
      expect(find.byType(DatabaseErrorScreen), findsNothing);
      expect(find.byType(OnboardingScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await good.close();
    });
  });

  group('the screen', () {
    Future<void> pumpScreen(
      WidgetTester tester, {
      Object? error,
      Future<SnapshotStore?> Function()? openSnapshots,
      Future<void> Function()? onRetry,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: DatabaseErrorScreen(
            error: error ?? _CorruptDatabase(),
            onRetry: onRetry ?? () async {},
            openSnapshots: openSnapshots ?? () async => null,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('Copy details gives the error class and message, no data', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(find.byKey(const ValueKey('db-error-copy-details-btn')));
      await tester.pump();

      expect(
        clipboard,
        'Stax could not open its database\n'
        'Error: _CorruptDatabase\n'
        'Message: file is not a database',
      );
      expect(clipboard, isNot(contains('Dr Mehta')));
      expect(clipboard, isNot(contains('SELECT')));
      expect(find.text('Details copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
    });

    test(
      'details from an error with no message field: first line, cut short',
      () {
        final details = databaseErrorDetails(
          FileSystemException('Cannot open file', '/data/stax.sqlite'),
        );
        expect(details, contains('Error: FileSystemException'));
        expect(details, contains('Message: Cannot open file'));

        final long = databaseErrorDetails(StateError('x' * 500));
        expect(long.split('\n').last.length, lessThan(220));
        final multi = databaseErrorDetails(
          Exception('disk I/O error\nrow: 4500 Swiggy'),
        );
        expect(multi, isNot(contains('Swiggy')));
      },
    );

    testWidgets('lists the two newest safety copies by path', (tester) async {
      final store = MemorySnapshotStore();
      await store.write('pre-restore-20261101-090000-000.json', '{}');
      await store.write('pre-restore-20261128-154502-123.json', '{}');
      await store.write('pre-restore-20261115-120000-000.json', '{}');
      await store.write('notes.txt', 'not ours');

      await pumpScreen(tester, openSnapshots: () async => store);
      await tester.pump();

      expect(find.text('Safety copies on this phone'), findsOneWidget);
      expect(
        find.text('/app/backups/pre-restore-20261128-154502-123.json'),
        findsOneWidget,
      );
      expect(
        find.text('/app/backups/pre-restore-20261115-120000-000.json'),
        findsOneWidget,
      );
      expect(find.textContaining('20261101'), findsNothing);
      expect(find.textContaining('notes.txt'), findsNothing);
    });

    testWidgets('no safety copies, or a store that cannot be opened: no list', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        openSnapshots: () async => MemorySnapshotStore(),
      );
      await tester.pump();
      expect(find.text('Safety copies on this phone'), findsNothing);

      await pumpScreen(
        tester,
        openSnapshots: () async => throw StateError('no channel'),
      );
      await tester.pump();
      expect(find.text('Safety copies on this phone'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('offers nothing destructive', (tester) async {
      await pumpScreen(tester);
      final buttons = find.byWidgetPredicate((w) => w is ButtonStyleButton);
      expect(buttons, findsNWidgets(2));
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Copy details'), findsOneWidget);
      for (final word in [
        'Erase',
        'Reset',
        'Delete',
        'Clear data',
        'Start over',
      ]) {
        expect(find.widgetWithText(ButtonStyleButton, word), findsNothing);
      }
    });

    testWidgets('Retry is disabled while a retry is running', (tester) async {
      var calls = 0;
      await pumpScreen(
        tester,
        onRetry: () async {
          calls++;
          await Future<void>.delayed(const Duration(seconds: 1));
        },
      );
      final retry = find.byKey(const ValueKey('db-error-retry-btn'));
      await tester.tap(retry);
      await tester.pump();
      expect(tester.widget<FilledButton>(retry).onPressed, isNull);
      await tester.tap(retry, warnIfMissed: false);
      await tester.pump(const Duration(seconds: 2));
      expect(calls, 1);
      expect(tester.widget<FilledButton>(retry).onPressed, isNotNull);
    });
  });
}
