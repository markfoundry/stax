// Dedicated widget test for Settings' "Erase all data" flow (see
// widget_test.dart's header comment on why this can't be exercised through
// the full app shell).

import 'dart:io';

import 'package:drift/drift.dart' show Value;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/platform_support.dart';
import 'package:stax/ui/screens/settings/settings_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/app_info.dart';

import 'memory_receipt_store.dart';
import 'memory_snapshot_store.dart';
import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  /// Extra provider overrides for one test (the file stores).
  var extraOverrides = const <Override>[];

  Future<void> pumpSettingsScreen(
    WidgetTester tester, {
    bool notificationsSupported = true,
  }) async {
    // The Preferences group (Profile/Currency/Theme/Categories/
    // Recurring) plus Data now runs past the default 800x600 test surface,
    // pushing "Erase all data" below the fold - taller viewport so it's
    // reachable without a scroll in the test itself.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          notificationsSupportedProvider.overrideWithValue(
            notificationsSupported,
          ),
          // The real stores ask path_provider, which has no responder here.
          if (extraOverrides.isEmpty) ...[
            receiptStoreProvider.overrideWithValue(() async => null),
            snapshotStoreProvider.overrideWithValue(() async => null),
          ],
          ...extraOverrides,
        ],
        child: MaterialApp(theme: AppTheme.dark, home: const SettingsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Drift's watch() streams stay open indefinitely, so pumpAndSettle right
  /// after pumpWidget would hang forever - but it's safe (and required, per
  /// widget_test.dart) once the tree is torn down at the end of a test, to
  /// drain the one-shot cleanup timers each subscription schedules on cancel.
  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<int> seedOneTransaction() async {
    final categories = await db.categoryRepository.getAll();
    final foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    return db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 1000,
        type: TransactionType.expense,
        categoryId: foodId,
        occurredAt: DateTime(2026, 7, 1),
      ),
    );
  }

  testWidgets('Erase all data confirms, then wipes data and shows a snackbar', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await seedOneTransaction();
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 500000,
        periodStart: DateTime(2026, 7),
      ),
    );

    await pumpSettingsScreen(tester);

    expect(find.text('Erase all data'), findsOneWidget);
    await tester.tap(find.text('Erase all data'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Erase all data?'), findsOneWidget);
    await tester.tap(find.text('Erase everything'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(await db.budgetRepository.getAll(), isEmpty);
    expect(find.text('All data erased'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Erase all data says what goes and removes the saved files too', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await seedOneTransaction();
    final receipts = MemoryReceiptStore()..put('a.jpg');
    final snapshots = MemorySnapshotStore();
    await snapshots.write('pre-restore-20261128-154502-123.json', '{}');
    extraOverrides = [
      receiptStoreProvider.overrideWithValue(() async => receipts),
      snapshotStoreProvider.overrideWithValue(() async => snapshots),
    ];
    addTearDown(() => extraOverrides = const []);

    await pumpSettingsScreen(tester);
    await tester.tap(find.text('Erase all data'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The dialog names each thing that is about to go.
    final message = find.text(eraseAllDataMessage);
    expect(message, findsOneWidget);
    for (final item in [
      'transactions',
      'receipt photos',
      'safety copies',
      'cannot be undone',
    ]) {
      expect(eraseAllDataMessage, contains(item));
    }

    await tester.tap(find.text('Erase everything'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(receipts.files, isEmpty, reason: 'receipt photos survived Erase');
    expect(snapshots.files, isEmpty, reason: 'safety copies survived Erase');
    expect(find.text('All data erased'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Cancelling Erase keeps the saved files', (tester) async {
    db = openTestDatabase(seed: true);
    final receipts = MemoryReceiptStore()..put('a.jpg');
    final snapshots = MemorySnapshotStore();
    await snapshots.write('pre-restore-20261128-154502-123.json', '{}');
    extraOverrides = [
      receiptStoreProvider.overrideWithValue(() async => receipts),
      snapshotStoreProvider.overrideWithValue(() async => snapshots),
    ];
    addTearDown(() => extraOverrides = const []);

    await pumpSettingsScreen(tester);
    await tester.tap(find.text('Erase all data'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(receipts.files, hasLength(1));
    expect(snapshots.files, hasLength(1));
    await drainPendingTimers(tester);
  });

  testWidgets('Cancelling the confirmation keeps existing data', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await seedOneTransaction();

    await pumpSettingsScreen(tester);

    await tester.tap(find.text('Erase all data'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(await db.transactionRepository.getAll(), hasLength(1));

    await drainPendingTimers(tester);
  });

  testWidgets('hides the unwired Month start row', (tester) async {
    db = openTestDatabase(seed: true);
    await pumpSettingsScreen(tester);

    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Month start'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets(
    'budget alert and bill reminder switches show where notifications work',
    (tester) async {
      db = openTestDatabase(seed: true);
      await pumpSettingsScreen(tester);

      expect(
        find.byKey(const ValueKey('settings-budget-alerts-switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-bill-reminders-switch')),
        findsOneWidget,
      );

      await drainPendingTimers(tester);
    },
  );

  testWidgets('Calculator keys switch is on by default and saves a change', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpSettingsScreen(tester);

    final haptics = recordHaptics(tester);
    const key = ValueKey('settings-calculator-pad-switch');
    expect(find.byKey(key), findsOneWidget);
    expect(
      tester
          .widget<Switch>(
            find.descendant(of: find.byKey(key), matching: find.byType(Switch)),
          )
          .value,
      isTrue,
    );

    await tester.tap(
      find.descendant(of: find.byKey(key), matching: find.byType(Switch)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect((await db.settingsRepository.getSettings()).calculatorPad, isFalse);
    expect(find.text('Basic numpad: digits only'), findsOneWidget);
    expect(haptics, ['selectionClick']);

    await drainPendingTimers(tester);
  });

  testWidgets('web hides switches for notifications that can never fire', (
    tester,
  ) async {
    db = openTestDatabase(seed: true);
    await pumpSettingsScreen(tester, notificationsSupported: false);

    expect(
      find.byKey(const ValueKey('settings-budget-alerts-switch')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('settings-bill-reminders-switch')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('settings-bill-reminder-lead-days')),
      findsNothing,
    );

    await drainPendingTimers(tester);
  });

  group('notifications blocked in Android settings', () {
    Switch switchOf(WidgetTester tester, String key) => tester.widget<Switch>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Switch),
      ),
    );

    Future<void> pumpBlocked(
      WidgetTester tester, {
      required bool allowed,
      bool grantOnRequest = false,
      List<String>? requests,
    }) async {
      db = openTestDatabase(seed: true);
      var granted = allowed;
      extraOverrides = [
        receiptStoreProvider.overrideWithValue(() async => null),
        snapshotStoreProvider.overrideWithValue(() async => null),
        notificationPermissionProvider.overrideWithValue((
          isAllowed: () async => granted,
          request: () async {
            requests?.add('request');
            if (grantOnRequest) granted = true;
            return granted;
          },
        )),
      ];
      addTearDown(() => extraOverrides = const []);
      await pumpSettingsScreen(tester);
    }

    testWidgets('the switches read Off and say why, though saved as on', (
      tester,
    ) async {
      await pumpBlocked(tester, allowed: false);

      final saved = await db.settingsRepository.getSettings();
      expect(saved.budgetAlertsEnabled, isTrue);
      expect(saved.billRemindersEnabled, isTrue);
      expect(switchOf(tester, 'settings-budget-alerts-switch').value, isFalse);
      expect(switchOf(tester, 'settings-bill-reminders-switch').value, isFalse);
      expect(
        find.text('Off: notifications are blocked for Stax'),
        findsNWidgets(2),
      );
      // No lead-time row for reminders that cannot show.
      expect(
        find.byKey(const ValueKey('settings-bill-reminder-lead-days')),
        findsNothing,
      );
      await drainPendingTimers(tester);
    });

    testWidgets('allowed: the switches show the saved values, no note', (
      tester,
    ) async {
      await pumpBlocked(tester, allowed: true);

      expect(switchOf(tester, 'settings-budget-alerts-switch').value, isTrue);
      expect(switchOf(tester, 'settings-bill-reminders-switch').value, isTrue);
      expect(
        find.text('Off: notifications are blocked for Stax'),
        findsNothing,
      );
      await drainPendingTimers(tester);
    });

    testWidgets('tapping a blocked switch asks again; still refused, it '
        'says where to allow it', (tester) async {
      final requests = <String>[];
      await pumpBlocked(tester, allowed: false, requests: requests);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('settings-bill-reminders-switch')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(requests, ['request']);
      expect(
        find.textContaining('Allow notifications for Stax'),
        findsOneWidget,
      );
      expect(switchOf(tester, 'settings-bill-reminders-switch').value, isFalse);
      // The saved choice is untouched.
      expect(
        (await db.settingsRepository.getSettings()).billRemindersEnabled,
        isTrue,
      );
      await tester.pump(const Duration(seconds: 5));
      await drainPendingTimers(tester);
    });

    testWidgets('granting on the second ask turns the switches back on', (
      tester,
    ) async {
      await pumpBlocked(tester, allowed: false, grantOnRequest: true);
      // Saved as off, so the tap means "turn on".
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(billRemindersEnabled: Value(false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('settings-bill-reminders-switch')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        (await db.settingsRepository.getSettings()).billRemindersEnabled,
        isTrue,
      );
      expect(switchOf(tester, 'settings-bill-reminders-switch').value, isTrue);
      expect(switchOf(tester, 'settings-budget-alerts-switch').value, isTrue);
      expect(
        find.text('Off: notifications are blocked for Stax'),
        findsNothing,
      );
      await drainPendingTimers(tester);
    });
  });

  group('About > Privacy policy', () {
    testWidgets('opens the hosted policy in the browser', (tester) async {
      db = openTestDatabase(seed: true);
      final opened = <Uri>[];
      extraOverrides = [
        receiptStoreProvider.overrideWithValue(() async => null),
        snapshotStoreProvider.overrideWithValue(() async => null),
        linkOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
      ];
      addTearDown(() => extraOverrides = const []);
      await pumpSettingsScreen(tester);

      expect(find.text('About'), findsOneWidget);
      final row = find.byKey(const ValueKey('settings-privacy-policy-link'));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pump();

      expect(opened, [
        Uri.parse('https://markfoundry.github.io/stax/privacy/'),
      ]);
      expect(kPrivacyPolicyUrl, 'https://markfoundry.github.io/stax/privacy/');
      expect(find.textContaining('Could not open'), findsNothing);
      await drainPendingTimers(tester);
    });

    testWidgets('with no browser, it shows the address instead', (
      tester,
    ) async {
      db = openTestDatabase(seed: true);
      extraOverrides = [
        receiptStoreProvider.overrideWithValue(() async => null),
        snapshotStoreProvider.overrideWithValue(() async => null),
        linkOpenerProvider.overrideWithValue((uri) async => false),
      ];
      addTearDown(() => extraOverrides = const []);
      await pumpSettingsScreen(tester);

      final row = find.byKey(const ValueKey('settings-privacy-policy-link'));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining('markfoundry.github.io/stax/privacy/'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await drainPendingTimers(tester);
    });
  });

  test('the Play checklist names the same privacy policy address', () {
    expect(
      File('docs/play/CHECKLIST.md').readAsStringSync(),
      contains(kPrivacyPolicyUrl),
    );
  });
}
