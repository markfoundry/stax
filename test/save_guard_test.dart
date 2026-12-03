// Re-entrancy and close-mid-save guards on the four save sheets/screens:
// a second tap in the same frame must not save twice, and while a save is in
// flight back, scrim tap and swipe-down must all leave the route open.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/recurring_rule_repository.dart';
import 'package:stax/data/local/daos/savings_goal_repository.dart';
import 'package:stax/data/local/daos/transaction_repository.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/goals/add_to_savings_sheet.dart';
import 'package:stax/ui/screens/goals/goal_form_sheet.dart';
import 'package:stax/ui/screens/settings/recurring_form_sheet.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

/// Holds a repository write open until [gate] completes, and reports through
/// [done] when the real write has finished (drift needs the real event loop,
/// so tests wait on [done] rather than on a fixed delay).
mixin _Gate {
  final gate = Completer<void>();
  final done = Completer<void>();
  int writes = 0;

  Future<T> run<T>(Future<T> Function() write) async {
    writes++;
    await gate.future;
    try {
      return await write();
    } finally {
      done.complete();
    }
  }
}

class _GatedGoalRepo extends SavingsGoalRepository with _Gate {
  _GatedGoalRepo(super.db);

  @override
  Future<int> create(SavingsGoalsCompanion entry) =>
      run(() => super.create(entry));

  @override
  Future<int> addToSaved(int id, int deltaPaise) =>
      run(() => super.addToSaved(id, deltaPaise));
}

class _GatedRecurringRepo extends RecurringRuleRepository with _Gate {
  _GatedRecurringRepo(super.db);

  @override
  Future<int> create(RecurringRulesCompanion entry) =>
      run(() => super.create(entry));
}

class _GatedTransactionRepo extends TransactionRepository with _Gate {
  _GatedTransactionRepo(super.db);

  @override
  Future<int> createWithTags(TransactionsCompanion entry, List<int> tagIds) =>
      run(() => super.createWithTags(entry, tagIds));
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  Future<void> bigSurface(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pumpOpener(
    WidgetTester tester, {
    required List<Override> overrides,
    required Widget Function(BuildContext) open,
  }) async {
    await bigSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), ...overrides],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpSheet(
    WidgetTester tester,
    Widget sheet, {
    required List<Override> overrides,
  }) => pumpOpener(
    tester,
    overrides: overrides,
    open: (context) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => sheet,
      );
      return const SizedBox.shrink();
    },
  );

  /// pumpAndSettle would hang on the open drift streams, so pump past the
  /// route transition by hand.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Opens the gate and waits for the real DB write to finish. Drift's
  /// futures need both the real event loop and fake-zone microtask flushes,
  /// so alternate the two until the write reports done.
  Future<void> land(WidgetTester tester, _Gate repo) async {
    repo.gate.complete();
    for (var i = 0; i < 200 && !repo.done.isCompleted; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    expect(repo.done.isCompleted, isTrue, reason: 'the write never finished');
    await settle(tester);
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  /// Every way of closing a sheet: scrim tap, back, swipe down. None may
  /// remove [sheetMarker] while a save is in flight.
  Future<void> expectCannotClose(
    WidgetTester tester,
    Finder sheetMarker,
  ) async {
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetMarker, findsOneWidget, reason: 'scrim tap closed the sheet');

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetMarker, findsOneWidget, reason: 'back closed the sheet');

    await tester.fling(sheetMarker, const Offset(0, 600), 2000);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetMarker, findsOneWidget, reason: 'swipe down closed the sheet');
  }

  group('AddToSavingsSheet', () {
    late int goalId;
    late _GatedGoalRepo repo;

    setUp(() async {
      goalId = await db.savingsGoalRepository.create(
        SavingsGoalsCompanion.insert(
          name: 'Trip',
          targetPaise: 500000,
          color: '#42A5F5',
          icon: 'flight',
        ),
      );
      repo = _GatedGoalRepo(db);
    });

    Future<void> open(WidgetTester tester) async {
      final goal = (await db.savingsGoalRepository.getById(goalId))!;
      await pumpSheet(
        tester,
        AddToSavingsSheet(goal: goal),
        overrides: [savingsGoalRepositoryProvider.overrideWithValue(repo)],
      );
      await tester.enterText(
        find.byKey(const ValueKey('goal-amount-field')),
        '100',
      );
    }

    testWidgets('two taps in one frame save once', (tester) async {
      await open(tester);
      final save = find.byKey(const ValueKey('goal-amount-save-btn'));
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();

      expect(repo.writes, 1);

      await land(tester, repo);
      await drain(tester);
    });

    testWidgets('cannot be closed mid-save, closes once it lands', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('goal-amount-save-btn')));
      await tester.pump();

      await expectCannotClose(
        tester,
        find.byKey(const ValueKey('goal-amount-field')),
      );

      await land(tester, repo);
      expect(find.byKey(const ValueKey('goal-amount-field')), findsNothing);
      expect(
        (await db.savingsGoalRepository.getById(goalId))!.savedPaise,
        10000,
      );
      await drain(tester);
    });

    testWidgets(
      'a swipe on the sheet handle strip can still close it, and the write lands whole',
      (tester) async {
        await open(tester);
        await tester.tap(find.byKey(const ValueKey('goal-amount-save-btn')));
        await tester.pump();

        // The handle strip is drawn by BottomSheet outside the sheet's
        // content, so CloseGuard cannot cover it.
        final sheetTop = tester.getTopLeft(find.byType(BottomSheet));
        await tester.flingFrom(
          sheetTop + const Offset(20, 20),
          const Offset(0, 600),
          2000,
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const ValueKey('goal-amount-field')), findsNothing);

        await land(tester, repo);
        expect(tester.takeException(), isNull);
        expect(
          (await db.savingsGoalRepository.getById(goalId))!.savedPaise,
          10000,
        );
        await drain(tester);
      },
    );

    testWidgets('can still be dismissed by scrim tap when idle', (
      tester,
    ) async {
      await open(tester);
      await tester.tapAt(const Offset(20, 20));
      await settle(tester);
      expect(find.byKey(const ValueKey('goal-amount-field')), findsNothing);
      await drain(tester);
    });
  });

  group('GoalFormSheet', () {
    testWidgets('two taps save once; cannot be closed mid-save', (
      tester,
    ) async {
      final repo = _GatedGoalRepo(db);
      await pumpSheet(
        tester,
        const GoalFormSheet(),
        overrides: [savingsGoalRepositoryProvider.overrideWithValue(repo)],
      );
      await tester.enterText(
        find.byKey(const ValueKey('goal-name-field')),
        'Laptop',
      );
      await tester.enterText(
        find.byKey(const ValueKey('goal-target-field')),
        '50000',
      );
      final save = find.byKey(const ValueKey('goal-save-btn'));
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();

      expect(repo.writes, 1);
      await expectCannotClose(
        tester,
        find.byKey(const ValueKey('goal-name-field')),
      );

      await land(tester, repo);
      expect(find.byKey(const ValueKey('goal-name-field')), findsNothing);
      expect(await db.savingsGoalRepository.getAll(), hasLength(1));
      await drain(tester);
    });
  });

  group('delete confirmation', () {
    // Two taps can land before the first confirm dialog has been built, so
    // the handler is invoked directly, twice, with no pump in between.
    testWidgets('GoalFormSheet opens one confirm dialog for two delete taps', (
      tester,
    ) async {
      final id = await db.savingsGoalRepository.create(
        SavingsGoalsCompanion.insert(
          name: 'Trip',
          targetPaise: 500000,
          color: '#42A5F5',
          icon: 'flight',
        ),
      );
      final goal = (await db.savingsGoalRepository.getById(id))!;
      await pumpSheet(tester, GoalFormSheet(editing: goal), overrides: []);

      final link = tester.widget<GestureDetector>(
        find.byKey(const ValueKey('goal-delete-link')),
      );
      link.onTap!();
      link.onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Delete this goal?'), findsOneWidget);
      await drain(tester);
    });

    testWidgets(
      'RecurringFormSheet opens one confirm dialog for two delete taps',
      (tester) async {
        final categories = await db.categoryRepository.getAll();
        final id = await db.recurringRuleRepository.create(
          RecurringRulesCompanion.insert(
            amountPaise: 150000,
            type: TransactionType.expense,
            categoryId: categories.first.id,
            frequency: RecurringFrequency.monthly,
            nextRunAt: DateTime(2026, 7, 1),
          ),
        );
        final rule = (await db.recurringRuleRepository.getById(id))!;
        await pumpSheet(
          tester,
          RecurringFormSheet(editing: rule),
          overrides: [],
        );

        final link = tester.widget<GestureDetector>(
          find.byKey(const ValueKey('recurring-delete-link')),
        );
        link.onTap!();
        link.onTap!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Delete this recurring entry?'), findsOneWidget);
        await drain(tester);
      },
    );
  });

  group('RecurringFormSheet', () {
    testWidgets('two taps save once; cannot be closed mid-save', (
      tester,
    ) async {
      final repo = _GatedRecurringRepo(db);
      await pumpSheet(
        tester,
        const RecurringFormSheet(),
        overrides: [recurringRuleRepositoryProvider.overrideWithValue(repo)],
      );
      await tester.enterText(
        find.byKey(const ValueKey('recurring-amount-field')),
        '199',
      );
      final save = find.byKey(const ValueKey('recurring-save-btn'));
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();

      expect(repo.writes, 1);
      await expectCannotClose(
        tester,
        find.byKey(const ValueKey('recurring-amount-field')),
      );

      await land(tester, repo);
      expect(
        find.byKey(const ValueKey('recurring-amount-field')),
        findsNothing,
      );
      expect(await db.recurringRuleRepository.getAll(), hasLength(1));
      await drain(tester);
    });
  });

  group('AddScreen', () {
    Future<void> openAdd(
      WidgetTester tester, {
      required List<Override> overrides,
      Transaction? editing,
    }) => pumpOpener(
      tester,
      overrides: overrides,
      open: (context) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => AddScreen(editing: editing)),
        );
        return const SizedBox.shrink();
      },
    );

    testWidgets('two taps save once; back and close icon blocked mid-save', (
      tester,
    ) async {
      final repo = _GatedTransactionRepo(db);
      await openAdd(
        tester,
        overrides: [transactionRepositoryProvider.overrideWithValue(repo)],
      );
      await tester.enterText(find.byType(TextField).first, '199');
      final save = find.byKey(const ValueKey('add-save-btn'));
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();

      expect(repo.writes, 1);

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('New expense'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('New expense'), findsOneWidget);

      await land(tester, repo);
      expect(find.text('New expense'), findsNothing);
      expect(await db.transactionRepository.getAll(), hasLength(1));
      await drain(tester);
    });

    testWidgets('two delete taps open one confirm dialog', (tester) async {
      final categories = await db.categoryRepository.getAll();
      final id = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 48000,
          type: TransactionType.expense,
          categoryId: categories.first.id,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );
      final tx = (await db.transactionRepository.getById(id))!;
      await openAdd(tester, overrides: [], editing: tx);

      final button = tester.widget<InkWell>(
        find.byKey(const ValueKey('add-delete-btn')),
      );
      button.onTap!();
      button.onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Delete this entry?'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the close icon leaves when nothing is saving', (tester) async {
      await openAdd(tester, overrides: []);
      await tester.tap(find.byIcon(Icons.close));
      await settle(tester);
      expect(find.text('New expense'), findsNothing);
      await drain(tester);
    });
  });
}
