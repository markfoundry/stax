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
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/goals/add_to_savings_sheet.dart';
import 'package:stax/ui/screens/goals/goal_form_sheet.dart';
import 'package:stax/ui/screens/settings/recurring_form_sheet.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

class _GatedGoalRepo extends SavingsGoalRepository {
  _GatedGoalRepo(super.db);
  final gate = Completer<void>();
  int writes = 0;

  @override
  Future<int> create(SavingsGoalsCompanion entry) async {
    writes++;
    await gate.future;
    return super.create(entry);
  }

  @override
  Future<int> addToSaved(int id, int deltaPaise) async {
    writes++;
    await gate.future;
    return super.addToSaved(id, deltaPaise);
  }
}

class _GatedRecurringRepo extends RecurringRuleRepository {
  _GatedRecurringRepo(super.db);
  final gate = Completer<void>();
  int writes = 0;

  @override
  Future<int> create(RecurringRulesCompanion entry) async {
    writes++;
    await gate.future;
    return super.create(entry);
  }
}

class _GatedTransactionRepo extends TransactionRepository {
  _GatedTransactionRepo(super.db);
  final gate = Completer<void>();
  int writes = 0;

  @override
  Future<int> createWithTags(
    TransactionsCompanion entry,
    List<int> tagIds,
  ) async {
    writes++;
    await gate.future;
    return super.createWithTags(entry, tagIds);
  }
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

  /// Opens [gate] and lets the real DB write finish before pumping: drift's
  /// futures need the real event loop, which the test's fake zone starves.
  Future<void> land(WidgetTester tester, Completer<void> gate) async {
    gate.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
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

      await land(tester, repo.gate);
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

      await land(tester, repo.gate);
      expect(find.byKey(const ValueKey('goal-amount-field')), findsNothing);
      expect(
        (await db.savingsGoalRepository.getById(goalId))!.savedPaise,
        10000,
      );
      await drain(tester);
    });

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

      await land(tester, repo.gate);
      expect(find.byKey(const ValueKey('goal-name-field')), findsNothing);
      expect(await db.savingsGoalRepository.getAll(), hasLength(1));
      await drain(tester);
    });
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

      await land(tester, repo.gate);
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
      expect(find.text('New entry'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('New entry'), findsOneWidget);

      await land(tester, repo.gate);
      expect(find.text('New entry'), findsNothing);
      expect(await db.transactionRepository.getAll(), hasLength(1));
      await drain(tester);
    });

    testWidgets('the close icon leaves when nothing is saving', (tester) async {
      await openAdd(tester, overrides: []);
      await tester.tap(find.byIcon(Icons.close));
      await settle(tester);
      expect(find.text('New entry'), findsNothing);
      await drain(tester);
    });
  });
}
