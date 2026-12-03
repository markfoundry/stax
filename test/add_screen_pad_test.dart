// The Add screen's in-app amount pad: it stands in for the system keyboard on
// the amount, evaluates sums, and gives way to the real keyboard for payee
// and note.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/add/amount_pad.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  /// Stands in for the system keyboard's height (logical px): the app sees it
  /// as the bottom view inset, exactly what the real keyboard reports.
  late ValueNotifier<double> keyboardHeight;

  setUp(() {
    db = openTestDatabase(seed: true);
    keyboardHeight = ValueNotifier(0);
  });
  tearDown(() => db.close());

  Future<void> pumpAdd(WidgetTester tester, {Transaction? editing}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => ValueListenableBuilder<double>(
            valueListenable: keyboardHeight,
            builder: (context, height, _) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(viewInsets: EdgeInsets.only(bottom: height)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AddScreen(editing: editing),
                  ),
                ),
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
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> drainPendingTimers(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey('add-pad-key-$name'));
  Finder saveKey() => find.byKey(const ValueKey('add-save-btn'));
  Finder amountField() => find.byKey(const ValueKey('add-amount-field'));
  Finder payeeField() => find.byKey(const ValueKey('add-payee-field'));
  Finder caption() => find.byKey(const ValueKey('add-amount-caption'));

  String amountText(WidgetTester tester) =>
      tester.widget<TextField>(amountField()).controller!.text;

  String captionText(WidgetTester tester) =>
      tester.widget<Text>(caption()).data!;

  Future<void> press(WidgetTester tester, List<String> names) async {
    for (final name in names) {
      await tester.tap(key(name));
      await tester.pump();
    }
  }

  /// The pad takes the lower part of a phone screen, so a field that does not
  /// show is reached by scrolling the form, as a user would.
  Future<void> tapScrolled(WidgetTester tester, Finder field) async {
    if (field.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(field);
      await tester.pump();
      await tester.pump(
        const Duration(milliseconds: 300),
      ); // a moving list ignores taps
    }
    await tester.tap(field);
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('the pad stands in for the keyboard', () {
    testWidgets('a new entry opens on the pad, with the amount focused', (
      tester,
    ) async {
      await pumpAdd(tester);

      expect(key('7'), findsOneWidget);
      expect(saveKey(), findsOneWidget);
      expect(find.text('Save expense'), findsNothing); // the bar is not stacked
      expect(
        tester.widget<TextField>(amountField()).keyboardType,
        TextInputType.none,
      );
      expect(
        tester.widget<TextField>(amountField()).focusNode!.hasFocus,
        isTrue,
      );

      await drainPendingTimers(tester);
    });

    testWidgets('keys build the amount and backspace takes one off', (
      tester,
    ) async {
      await pumpAdd(tester);

      await press(tester, ['1', '2', '0', 'dot', '5']);
      expect(amountText(tester), '120.5');
      await press(tester, ['backspace', 'backspace']);
      expect(amountText(tester), '120');

      await drainPendingTimers(tester);
    });

    testWidgets('holding backspace clears the amount', (tester) async {
      await pumpAdd(tester);
      await press(tester, ['4', '8', '0']);

      await tester.longPress(key('backspace'));
      await tester.pump();
      expect(amountText(tester), '');

      await drainPendingTimers(tester);
    });

    testWidgets('a sum shows its result live, a plain number shows none', (
      tester,
    ) async {
      await pumpAdd(tester);
      expect(captionText(tester), 'Amount spent');

      await press(tester, ['1', '2', '0']);
      expect(captionText(tester), 'Amount spent');

      await press(tester, ['plus', '4', '5']);
      expect(amountText(tester), '120+45');
      expect(captionText(tester), '= ₹165');

      await press(tester, ['divide', '4']);
      expect(captionText(tester), '= ₹131.25'); // 120 + 45 / 4, paise kept

      await drainPendingTimers(tester);
    });

    testWidgets('a sum that cannot be an amount says why', (tester) async {
      await pumpAdd(tester);

      await press(tester, ['5', 'divide', '0']);
      expect(captionText(tester), "Can't divide by zero");

      await press(tester, ['backspace', 'backspace', 'minus', '9']);
      expect(amountText(tester), '5−9');
      expect(captionText(tester), 'Amount must be more than zero');

      // Half a sum is not an error to shout about.
      await press(tester, ['backspace', 'backspace', 'plus']);
      expect(amountText(tester), '5+');
      expect(captionText(tester), 'Amount spent');

      await drainPendingTimers(tester);
    });

    testWidgets('= works the sum out into one number', (tester) async {
      await pumpAdd(tester);
      await press(tester, ['1', '0', '0', 'divide', '3', 'equals']);
      expect(amountText(tester), '33.33');
      expect(captionText(tester), 'Amount spent');

      // Nothing to work out: the text stays.
      await press(tester, ['plus', 'equals']);
      expect(amountText(tester), '33.33+');

      await drainPendingTimers(tester);
    });

    testWidgets('the amount still takes typed text', (tester) async {
      await pumpAdd(tester);

      await tester.enterText(amountField(), '12.5*4');
      await tester.pump();
      expect(captionText(tester), '= ₹50');

      await tester.enterText(amountField(), 'a1b2');
      expect(amountText(tester), '12'); // letters never get in

      await drainPendingTimers(tester);
    });
  });

  group('leaving the screen', () {
    testWidgets(
      'Back puts the pad away first, keeping the amount, then leaves',
      (tester) async {
        await pumpAdd(tester);
        await press(tester, ['4', '8']);

        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('New expense'), findsOneWidget);
        expect(key('7'), findsNothing);
        expect(find.text('Save expense'), findsOneWidget);
        expect(amountText(tester), '48');

        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('New expense'), findsNothing);
        expect(await db.transactionRepository.getAll(), isEmpty);

        await drainPendingTimers(tester);
      },
    );

    testWidgets('the pad comes back after Back when the amount is tapped', (
      tester,
    ) async {
      await pumpAdd(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(key('7'), findsNothing);

      await tester.tap(amountField());
      await tester.pump();
      expect(key('7'), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('the close icon leaves at once, with the pad up', (
      tester,
    ) async {
      await pumpAdd(tester);
      expect(key('7'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('New expense'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('with the payee keyboard up, Back leaves in one press', (
      tester,
    ) async {
      await pumpAdd(tester);
      await tapScrolled(tester, payeeField());
      expect(key('7'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('New expense'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('an edit has no pad up, so Back leaves in one press', (
      tester,
    ) async {
      final food = (await db.categoryRepository.getAll()).first.id;
      final id = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 48000,
          type: TransactionType.expense,
          categoryId: food,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );
      await pumpAdd(
        tester,
        editing: (await db.transactionRepository.getById(id))!,
      );

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Edit'), findsNothing);

      await drainPendingTimers(tester);
    });
  });

  group('the light theme', () {
    testWidgets('lays out and works', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(theme: AppTheme.light, home: const AddScreen()),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(tester.takeException(), isNull);

      await press(tester, ['1', '2', 'times', '3']);
      expect(captionText(tester), '= ₹36');
      await tester.tap(saveKey());
      await settle(tester);
      expect(
        (await db.transactionRepository.getAll()).single.amountPaise,
        3600,
      );

      await drainPendingTimers(tester);
    });
  });

  group('on a small phone with large text', () {
    for (final (name, width, height, scale) in [
      // The test font is as wide as it is tall, far wider than the real one,
      // so these sizes are roomier than a phone's worst case on purpose.
      ('320x568 at 1x', 320.0, 568.0, 1.0),
      ('360x640 at 1.15x', 360.0, 640.0, 1.15),
    ]) {
      testWidgets('$name: nothing overflows and Save stays reachable', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width * 3, height * 3);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: AppTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: const AddScreen(),
            ),
          ),
        );
        await tester.pump();
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }

        // A RenderFlex overflow would have been reported as an exception.
        expect(tester.takeException(), isNull);
        expect(key('7'), findsOneWidget);
        expect(saveKey().hitTestable(), findsOneWidget);
        final pad = tester.getRect(find.byType(AmountPad));
        expect(pad.bottom, lessThanOrEqualTo(height));
        expect(pad.left, greaterThanOrEqualTo(0));
        expect(pad.right, lessThanOrEqualTo(width));

        // The amount stays in view above the pad.
        expect(
          tester.getRect(amountField()).bottom,
          lessThan(tester.getRect(find.byType(AmountPad)).top),
        );

        await drainPendingTimers(tester);
      });
    }
  });

  group('saving from the pad', () {
    testWidgets('Save evaluates a sum that was never worked out', (
      tester,
    ) async {
      await pumpAdd(tester);
      await press(tester, ['1', '2', '0', 'plus', '4', '5']);

      await tester.tap(saveKey());
      await settle(tester);

      final saved = (await db.transactionRepository.getAll()).single;
      expect(saved.amountPaise, 16500);
      expect(saved.type, TransactionType.expense);

      await drainPendingTimers(tester);
    });

    testWidgets('Save refuses a sum that is not finished', (tester) async {
      await pumpAdd(tester);
      await press(tester, ['1', '2', '0', 'plus']);

      await tester.tap(saveKey());
      await settle(tester);

      expect(
        find.text('Finish the sum or remove the last sign'),
        findsOneWidget,
      );
      expect(await db.transactionRepository.getAll(), isEmpty);

      await drainPendingTimers(tester);
    });

    testWidgets('Save refuses an empty amount and a divide by zero', (
      tester,
    ) async {
      await pumpAdd(tester);

      await tester.tap(saveKey());
      await settle(tester);
      expect(find.text('Enter a valid amount'), findsOneWidget);

      await press(tester, ['5', 'divide', '0']);
      await tester.tap(saveKey());
      await settle(tester);
      expect(find.text("Can't divide by zero"), findsWidgets);
      expect(await db.transactionRepository.getAll(), isEmpty);

      await drainPendingTimers(tester);
    });

    testWidgets('Save & add another keeps the pad up for the next entry', (
      tester,
    ) async {
      await pumpAdd(tester);
      await press(tester, ['7', '5']);

      await tester.tap(
        find.byKey(const ValueKey('add-save-and-add-another-btn')),
      );
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(await db.transactionRepository.getAll(), hasLength(1));
      expect(amountText(tester), '');
      expect(key('7'), findsOneWidget);
      expect(
        tester.widget<TextField>(amountField()).focusNode!.hasFocus,
        isTrue,
      );

      await press(tester, ['9']);
      await tester.tap(saveKey());
      await settle(tester);
      expect(
        (await db.transactionRepository.getAll()).map((t) => t.amountPaise),
        unorderedEquals([7500, 900]),
      );

      await drainPendingTimers(tester);
    });

    testWidgets('holding Save saves and adds another', (tester) async {
      await pumpAdd(tester);
      await press(tester, ['6', '0']);

      await tester.longPress(saveKey());
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(await db.transactionRepository.getAll(), hasLength(1));
      expect(amountText(tester), '');
      expect(find.text('New expense'), findsOneWidget); // still on the screen

      await drainPendingTimers(tester);
    });

    testWidgets('Save & add another returns to the pad from the payee field', (
      tester,
    ) async {
      await pumpAdd(tester);
      await press(tester, ['2', '0']);
      await tapScrolled(tester, payeeField());
      expect(key('7'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('add-save-and-add-another-btn')),
      );
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(await db.transactionRepository.getAll(), hasLength(1));
      expect(key('7'), findsOneWidget);
      expect(
        tester.widget<TextField>(amountField()).focusNode!.hasFocus,
        isTrue,
      );

      await drainPendingTimers(tester);
    });
  });

  group('the system keyboard and the pad take turns', () {
    testWidgets('payee brings the bar back, amount brings the pad back', (
      tester,
    ) async {
      await pumpAdd(tester);
      expect(key('7'), findsOneWidget);

      await tapScrolled(tester, payeeField());
      expect(key('7'), findsNothing);
      expect(find.text('Save expense'), findsOneWidget);
      expect(find.text('Save & add another'), findsOneWidget);

      await tester.tap(amountField());
      await tester.pump();
      expect(key('7'), findsOneWidget);
      expect(find.text('Save expense'), findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('add-note-field'))); // note
      await tester.pump();
      expect(key('7'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('the bar saves too, with the keyboard up', (tester) async {
      await pumpAdd(tester);
      await press(tester, ['3', '5']);
      await tapScrolled(tester, payeeField());

      await tester.tap(saveKey());
      await settle(tester);
      expect(
        (await db.transactionRepository.getAll()).single.amountPaise,
        3500,
      );

      await drainPendingTimers(tester);
    });

    testWidgets('the pad is never under the system keyboard', (tester) async {
      await pumpAdd(tester);
      final screenHeight = tester.view.physicalSize.height / 3;

      // Keyboard up for payee: no pad at all, and the bar clears it.
      await tapScrolled(tester, payeeField());
      keyboardHeight.value = 300;
      await tester.pump();
      expect(key('7'), findsNothing);
      expect(
        tester.getBottomLeft(saveKey()).dy,
        lessThanOrEqualTo(screenHeight - 300),
      );

      // Keyboard still sliding down while the pad comes back: the pad rides
      // above it rather than behind it.
      await tester.tap(amountField());
      await tester.pump();
      expect(key('7'), findsOneWidget);
      expect(
        tester.getBottomLeft(key('7')).dy,
        lessThanOrEqualTo(screenHeight - 300),
      );
      expect(
        tester.getBottomLeft(saveKey()).dy,
        lessThanOrEqualTo(screenHeight - 300),
      );

      await drainPendingTimers(tester);
    });

    testWidgets('a key press does not count as a tap outside the amount', (
      tester,
    ) async {
      // Desktop and web drop a field's focus on any tap outside it.
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await pumpAdd(tester);
        final finger = await tester.startGesture(tester.getCenter(key('7')));
        await tester.pump(const Duration(milliseconds: 50));
        await finger.up();
        await tester.pump(const Duration(milliseconds: 100));

        expect(amountText(tester), '7');
        expect(
          tester.widget<TextField>(amountField()).focusNode!.hasFocus,
          isTrue,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await drainPendingTimers(tester);
    });

    testWidgets('a picker or menu taking focus does not swap the pad out', (
      tester,
    ) async {
      await pumpAdd(tester);
      expect(key('7'), findsOneWidget);

      tester.widget<TextField>(amountField()).focusNode!.unfocus();
      await tester.pump();

      expect(key('7'), findsOneWidget);
      expect(saveKey(), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets(
      'an edit opens on the plain bar, and the amount opens the pad',
      (tester) async {
        final food = (await db.categoryRepository.getAll()).first.id;
        final id = await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 48000,
            type: TransactionType.expense,
            categoryId: food,
            occurredAt: DateTime(2026, 7, 1),
          ),
        );
        final tx = (await db.transactionRepository.getById(id))!;
        await pumpAdd(tester, editing: tx);

        expect(key('7'), findsNothing);
        expect(find.text('Save changes'), findsOneWidget);
        await tester.drag(find.byType(ListView), const Offset(0, -1000));
        await tester.pump();
        expect(find.text('Delete transaction'), findsOneWidget);
        await tester.drag(find.byType(ListView), const Offset(0, 1000));
        await tester.pump();

        await tester.tap(amountField());
        await tester.pump();
        expect(key('7'), findsOneWidget);
        expect(find.text('Save & add another'), findsNothing);

        await press(tester, ['backspace', 'backspace', 'backspace', '9', '9']);
        expect(amountText(tester), '99');
        await tester.tap(saveKey());
        await settle(tester);
        expect((await db.transactionRepository.getById(id))!.amountPaise, 9900);

        await drainPendingTimers(tester);
      },
    );
  });
  group('basic numpad (calculator keys off)', () {
    Future<void> turnCalculatorOff() => db.settingsRepository.updateSettings(
      const SettingsCompanion(calculatorPad: Value(false)),
    );

    testWidgets('shows digits and 00 but no operators or equals', (
      tester,
    ) async {
      await turnCalculatorOff();
      await pumpAdd(tester);
      await settle(tester);

      expect(key('7'), findsOneWidget);
      expect(key('double-zero'), findsOneWidget);
      for (final name in ['plus', 'minus', 'times', 'divide', 'equals']) {
        expect(key(name), findsNothing, reason: name);
      }

      await press(tester, ['2', '5', 'double-zero']);
      expect(amountText(tester), '2,500');
      await tester.tap(saveKey());
      await settle(tester);
      final saved = await db.transactionRepository.getAll();
      expect(saved.single.amountPaise, 250000);

      await drainPendingTimers(tester);
    });

    testWidgets('a hardware keyboard cannot type a sum either', (tester) async {
      await turnCalculatorOff();
      await pumpAdd(tester);
      await settle(tester);

      await tester.enterText(amountField(), '120+45');
      await tester.pump();
      expect(amountText(tester), '12,045');

      await drainPendingTimers(tester);
    });

    testWidgets('the calculator pad is still the default', (tester) async {
      await pumpAdd(tester);
      await settle(tester);

      expect(key('plus'), findsOneWidget);
      expect(key('equals'), findsOneWidget);
      expect(key('double-zero'), findsNothing);

      await drainPendingTimers(tester);
    });
  });
  group('the amount is grouped as it is typed', () {
    testWidgets('lakh grouping on the pad, a point and decimals after', (
      tester,
    ) async {
      await pumpAdd(tester);
      await settle(tester);

      await press(tester, ['1', '2', '3', '4', '5', '6', '7']);
      expect(amountText(tester), '12,34,567');
      await press(tester, ['dot', '5']);
      expect(amountText(tester), '12,34,567.5');

      // Backspace removes a character at a time and the commas regroup.
      await press(tester, ['backspace', 'backspace', 'backspace']);
      expect(amountText(tester), '1,23,456');
      await press(tester, ['7', 'dot', '5']);
      expect(amountText(tester), '12,34,567.5');

      await tester.tap(saveKey());
      await settle(tester);
      final saved = await db.transactionRepository.getAll();
      expect(saved.single.amountPaise, 123456750);

      await drainPendingTimers(tester);
    });

    testWidgets('each number in a sum is grouped and the sum still works', (
      tester,
    ) async {
      await pumpAdd(tester);
      await settle(tester);

      await press(tester, ['1', '0', '0', '0', 'plus', '2', '5', '0', '0']);
      expect(amountText(tester), '1,000+2,500');
      expect(captionText(tester), '= ₹3,500');

      await press(tester, ['equals']);
      expect(amountText(tester), '3,500');

      await drainPendingTimers(tester);
    });

    testWidgets('an edit opens with its amount grouped', (tester) async {
      final food = (await db.categoryRepository.getAll()).first.id;
      final id = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 12345600,
          type: TransactionType.expense,
          categoryId: food,
          occurredAt: DateTime(2026, 7, 1),
        ),
      );
      final tx = (await db.transactionRepository.getById(id))!;
      await pumpAdd(tester, editing: tx);

      expect(amountText(tester), '1,23,456');

      await drainPendingTimers(tester);
    });

    testWidgets('typed commas are dropped, the grouping is automatic', (
      tester,
    ) async {
      await pumpAdd(tester);
      await settle(tester);

      await tester.enterText(amountField(), '1,2,3,4');
      await tester.pump();
      expect(amountText(tester), '1,234');

      await drainPendingTimers(tester);
    });
  });
}
