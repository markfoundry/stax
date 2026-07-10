// Dedicated widget test for GoalsScreen's create -> add-to-savings -> edit
// -> delete loop (see widget_test.dart's header comment on why this can't
// be exercised through the full app shell).

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/goals/goals_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  /// Tall enough that the whole add/edit sheet (name, target, deadline, 8
  /// color swatches, 24 icons, save + delete) renders without needing to
  /// scroll to reach an off-screen control mid-test - same fix as
  /// categories_screen_test.dart's identical sheet.
  Future<void> pumpGoalsScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.dark, home: const GoalsScreen()),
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

  Future<int> createTripGoal({int savedPaise = 0}) {
    return db.savingsGoalRepository.create(
      SavingsGoalsCompanion.insert(
        name: 'Trip',
        targetPaise: 500000,
        savedPaise: Value(savedPaise),
        color: '#42A5F5',
        icon: 'flight',
      ),
    );
  }

  testWidgets('shows the empty state with no savings goals', (tester) async {
    db = openTestDatabase();
    await pumpGoalsScreen(tester);

    expect(find.text('No savings goals yet'), findsOneWidget);

    await drainPendingTimers(tester);
  });

  testWidgets('Add goal creates it via the form sheet', (tester) async {
    db = openTestDatabase();
    await pumpGoalsScreen(tester);

    await tester.tap(find.text('+ Add goal'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Title and (not-yet-editing) save button both read "Add goal" - two
    // matches, not one, confirms the sheet is open.
    expect(find.text('Add goal'), findsNWidgets(2));
    expect(find.text('No deadline'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('goal-name-field')),
      'New laptop',
    );
    await tester.enterText(
      find.byKey(const ValueKey('goal-target-field')),
      '80000',
    );
    await tester.tap(find.byKey(const ValueKey('goal-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('New laptop'), findsOneWidget);
    final created = (await db.savingsGoalRepository.getAll()).firstWhere(
      (g) => g.name == 'New laptop',
    );
    expect(created.targetPaise, 8000000);
    expect(created.savedPaise, 0);
    expect(created.icon, 'savings'); // default icon

    await drainPendingTimers(tester);
  });

  testWidgets('Picking a color and icon persists them', (tester) async {
    db = openTestDatabase();
    await pumpGoalsScreen(tester);

    await tester.tap(find.text('+ Add goal'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const ValueKey('goal-name-field')),
      'Trip',
    );
    await tester.enterText(
      find.byKey(const ValueKey('goal-target-field')),
      '5000',
    );
    await tester.tap(find.byIcon(Icons.flight));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('goal-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final created = (await db.savingsGoalRepository.getAll()).firstWhere(
      (g) => g.name == 'Trip',
    );
    expect(created.icon, 'flight');

    await drainPendingTimers(tester);
  });

  testWidgets(
    'Tapping a goal opens Add to savings and adds to the saved amount',
    (tester) async {
      db = openTestDatabase();
      final id = await createTripGoal(savedPaise: 20000);
      await pumpGoalsScreen(tester);

      await tester.tap(find.text('Trip'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Title and the (default "Add money" mode) save button both read
      // "Add to savings" - two matches confirms the sheet opened in add mode.
      expect(find.text('Add to savings'), findsNWidgets(2));

      await tester.enterText(
        find.byKey(const ValueKey('goal-amount-field')),
        '300',
      );
      await tester.tap(find.byKey(const ValueKey('goal-amount-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final updated = await db.savingsGoalRepository.getById(id);
      expect(updated!.savedPaise, 50000); // 20000 + 30000

      await drainPendingTimers(tester);
    },
  );

  testWidgets('Set total mode overwrites the saved amount directly', (
    tester,
  ) async {
    db = openTestDatabase();
    final id = await createTripGoal(savedPaise: 20000);
    await pumpGoalsScreen(tester);

    await tester.tap(find.text('Trip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Set total'));
    await tester.pump();

    // Switching modes prefills the field with the current saved amount
    // (200 = 20000 paise) instead of leaving it blank like "add" mode does.
    expect(find.text('200'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('goal-amount-field')),
      '150',
    );
    await tester.tap(find.byKey(const ValueKey('goal-amount-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final updated = await db.savingsGoalRepository.getById(id);
    expect(updated!.savedPaise, 15000); // overwritten, not added

    await drainPendingTimers(tester);
  });

  testWidgets('Tapping the edit icon opens edit mode and renaming updates it', (
    tester,
  ) async {
    db = openTestDatabase();
    await createTripGoal();
    await pumpGoalsScreen(tester);

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit goal'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('goal-name-field')),
      'Bali trip',
    );
    await tester.tap(find.byKey(const ValueKey('goal-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Bali trip'), findsOneWidget);
    expect(find.text('Trip'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('Delete link removes the goal after confirmation', (
    tester,
  ) async {
    db = openTestDatabase();
    final id = await createTripGoal();
    await pumpGoalsScreen(tester);

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('goal-delete-link')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Delete this goal?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await db.savingsGoalRepository.getById(id), isNull);
    expect(find.text('Trip'), findsNothing);

    await drainPendingTimers(tester);
  });

  testWidgets('Cancelling the delete confirmation keeps the goal', (
    tester,
  ) async {
    db = openTestDatabase();
    await createTripGoal();
    await pumpGoalsScreen(tester);

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('goal-delete-link')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Edit goal'), findsOneWidget); // sheet still open
    final goals = await db.savingsGoalRepository.getAll();
    expect(goals.any((g) => g.name == 'Trip'), isTrue);

    await drainPendingTimers(tester);
  });
}
