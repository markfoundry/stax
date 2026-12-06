// Dedicated widget test for Settings' "Erase all data" flow (see
// widget_test.dart's header comment on why this can't be exercised through
// the full app shell).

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

  // In-memory stand-ins: the real stores ask path_provider, which has no
  // responder here.
  late MemoryReceiptStore receipts;
  late MemorySnapshotStore snapshots;
  setUp(() {
    receipts = MemoryReceiptStore();
    snapshots = MemorySnapshotStore();
  });

  Future<void> pumpSettingsScreen(
    WidgetTester tester, {
    bool notificationsSupported = true,
    List<Override> overrides = const [],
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
          receiptStoreProvider.overrideWithValue(() async => receipts),
          snapshotStoreProvider.overrideWithValue(() async => snapshots),
          ...overrides,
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

  testWidgets('Erase all data says what goes; Cancel keeps the saved files, '
      'confirming removes them', (tester) async {
    db = openTestDatabase(seed: true);
    await seedOneTransaction();
    receipts.put('a.jpg');
    await snapshots.write('pre-restore-20261128-154502-123.json', '{}');
    await pumpSettingsScreen(tester);

    Future<void> eraseThen(String button) async {
      await tester.tap(find.text('Erase all data'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(eraseAllDataMessage), findsOneWidget);
      await tester.tap(find.text(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    // The dialog names each thing that is about to go.
    for (final item in ['transactions', 'receipt photos', 'safety copies']) {
      expect(eraseAllDataMessage, contains(item));
    }
    await eraseThen('Cancel');
    expect((receipts.files.length, snapshots.files.length), (1, 1));

    await eraseThen('Erase everything');
    expect(await db.transactionRepository.getAll(), isEmpty);
    expect(receipts.files, isEmpty, reason: 'receipt photos survived Erase');
    expect(snapshots.files, isEmpty, reason: 'safety copies survived Erase');
    expect(find.text('All data erased'), findsOneWidget);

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
    const bills = 'settings-bill-reminders-switch';
    const budgets = 'settings-budget-alerts-switch';
    const note = 'Off: notifications are blocked for Stax';
    Finder switchIn(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(Switch),
    );
    bool isOn(WidgetTester tester, String key) =>
        tester.widget<Switch>(switchIn(key)).value;

    Future<void> tapBills(WidgetTester tester) async {
      await tester.tap(switchIn(bills));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('the switches read Off and say why; a tap asks again and, '
        'refused, says where to allow it', (tester) async {
      db = openTestDatabase(seed: true);
      var asked = 0;
      await pumpSettingsScreen(
        tester,
        overrides: [
          notificationPermissionProvider.overrideWithValue((
            isAllowed: () async => false,
            request: () async {
              asked++;
              return false;
            },
          )),
        ],
      );

      // Saved as on, shown as off: nothing would be delivered.
      expect((isOn(tester, bills), isOn(tester, budgets)), (false, false));
      expect(find.text(note), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey('settings-bill-reminder-lead-days')),
        findsNothing,
      );

      await tapBills(tester);
      expect(asked, 1);
      expect(
        find.textContaining('Allow notifications for Stax'),
        findsOneWidget,
      );
      expect(isOn(tester, bills), isFalse);
      // The saved choice is untouched.
      final saved = await db.settingsRepository.getSettings();
      expect(saved.billRemindersEnabled, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await drainPendingTimers(tester);
    });

    testWidgets('granting on the second ask applies the tap and clears the '
        'note', (tester) async {
      db = openTestDatabase(seed: true);
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(billRemindersEnabled: Value(false)),
      );
      var granted = false;
      await pumpSettingsScreen(
        tester,
        overrides: [
          notificationPermissionProvider.overrideWithValue((
            isAllowed: () async => granted,
            request: () async => granted = true,
          )),
        ],
      );

      await tapBills(tester);

      final saved = await db.settingsRepository.getSettings();
      expect(saved.billRemindersEnabled, isTrue);
      expect((isOn(tester, bills), isOn(tester, budgets)), (true, true));
      expect(find.text(note), findsNothing);
      await drainPendingTimers(tester);
    });
  });

  testWidgets('About > Privacy policy opens the hosted policy; with no '
      'browser it shows the address', (tester) async {
    db = openTestDatabase(seed: true);
    final opened = <Uri>[];
    var browser = true;
    await pumpSettingsScreen(
      tester,
      overrides: [
        linkOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return browser;
        }),
      ],
    );
    final row = find.byKey(const ValueKey('settings-privacy-policy-link'));
    await tester.ensureVisible(row);

    await tester.tap(row);
    await tester.pump();
    expect(opened, [Uri.parse('https://markfoundry.github.io/stax/privacy/')]);
    expect(find.textContaining('Could not open'), findsNothing);

    browser = false;
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining(kPrivacyPolicyUrl), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await drainPendingTimers(tester);
  });
}
