// The Add screen's date and time chips: Today, Yesterday and Pick date set
// the day, the time chip sets the time, and no flow opens both pickers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/choice_pill.dart';
import 'package:stax/utils/clock.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  // Mid-day on a mid-month day, so neither midnight nor a month edge can move
  // "today" or "yesterday" under a test, in any time zone.
  final fixedNow = DateTime(2026, 7, 15, 12, 30);

  setUp(() {
    db = openTestDatabase(seed: true);
    appNow = () => fixedNow;
  });

  tearDown(() async {
    appNow = DateTime.now;
    await db.close();
  });

  Future<void> pumpAdd(
    WidgetTester tester, {
    Transaction? editing,
    double widthDp = 360,
  }) async {
    tester.view.physicalSize = Size(widthDp * 3, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark,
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

  Finder todayChip() => find.byKey(const ValueKey('add-date-chip-today'));
  Finder yesterdayChip() =>
      find.byKey(const ValueKey('add-date-chip-yesterday'));
  Finder pickChip() => find.byKey(const ValueKey('add-date-chip-pick'));
  Finder timeChip() => find.byKey(const ValueKey('add-time-chip'));

  /// The chip is the chosen one (fill and border; date chips carry no tick).
  Finder chosen(Finder chip) => find.descendant(
    of: chip,
    matching: find.byWidgetPredicate((w) => w is ChoicePill && w.selected),
  );

  Finder calendarGlyph() => find.descendant(
    of: pickChip(),
    matching: find.byIcon(Icons.calendar_today_outlined),
  );

  Future<void> tapChip(WidgetTester tester, Finder chip) async {
    // Under the pad a chip on the second line needs the form scrolled.
    if (chip.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<DateTime> saveAndRead(WidgetTester tester) async {
    // Back to the top, where the amount is.
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '10',
    );
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return (await db.transactionRepository.getAll()).first.occurredAt;
  }

  /// Taps [day] on the open calendar and confirms.
  Future<void> pickDay(WidgetTester tester, int day) async {
    await tester.tap(find.text('$day').last);
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a new entry starts on Today, right now', (tester) async {
    await pumpAdd(tester);

    expect(chosen(todayChip()), findsOneWidget);
    expect(chosen(yesterdayChip()), findsNothing);
    // Until a date is picked the chip is just the calendar glyph.
    expect(calendarGlyph(), findsOneWidget);
    expect(
      find.descendant(of: pickChip(), matching: find.byType(Text)),
      findsNothing,
    );
    expect(
      find.descendant(of: timeChip(), matching: find.text('12:30 PM')),
      findsOneWidget,
    );
    expect(find.text('Date & time'), findsNothing);

    expect(await saveAndRead(tester), fixedNow);
    await drainPendingTimers(tester);
  });

  testWidgets('Yesterday and Today move the day and keep the time as now', (
    tester,
  ) async {
    await pumpAdd(tester);

    await tapChip(tester, yesterdayChip());
    expect(chosen(yesterdayChip()), findsOneWidget);
    expect(chosen(todayChip()), findsNothing);
    expect(
      find.descendant(of: timeChip(), matching: find.text('12:30 PM')),
      findsOneWidget,
    );

    await tapChip(tester, todayChip());
    expect(chosen(todayChip()), findsOneWidget);
    expect(chosen(yesterdayChip()), findsNothing);

    await tapChip(tester, yesterdayChip());
    expect(await saveAndRead(tester), DateTime(2026, 7, 14, 12, 30));
    await drainPendingTimers(tester);
  });

  testWidgets('Yesterday on the 1st is the last day of the month before', (
    tester,
  ) async {
    appNow = () => DateTime(2026, 3, 1, 8, 5);
    await pumpAdd(tester);

    await tapChip(tester, yesterdayChip());
    expect(await saveAndRead(tester), DateTime(2026, 2, 28, 8, 5));
    await drainPendingTimers(tester);
  });

  testWidgets('Pick date opens the calendar alone and keeps the time', (
    tester,
  ) async {
    await pumpAdd(tester);

    await tapChip(tester, pickChip());
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(find.byType(TimePickerDialog), findsNothing);

    await pickDay(tester, 10);
    // No second dialog follows the first.
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.byType(TimePickerDialog), findsNothing);

    expect(
      find.descendant(of: pickChip(), matching: find.text('10 Jul')),
      findsOneWidget,
    );
    expect(
      chosen(pickChip()),
      findsOneWidget,
    ); // a picked day is the chosen one
    expect(chosen(todayChip()), findsNothing);
    expect(chosen(yesterdayChip()), findsNothing);
    expect(
      find.descendant(of: timeChip(), matching: find.text('12:30 PM')),
      findsOneWidget,
    );

    expect(await saveAndRead(tester), DateTime(2026, 7, 10, 12, 30));
    await drainPendingTimers(tester);
  });

  testWidgets('cancelling the calendar changes nothing', (tester) async {
    await pumpAdd(tester);

    await tapChip(tester, pickChip());
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(chosen(todayChip()), findsOneWidget);
    expect(await saveAndRead(tester), fixedNow);
    await drainPendingTimers(tester);
  });

  testWidgets('picking today or yesterday on the calendar selects that chip', (
    tester,
  ) async {
    await pumpAdd(tester);
    await tapChip(tester, pickChip());
    await pickDay(tester, 14);

    expect(chosen(yesterdayChip()), findsOneWidget);
    // Until a date is picked the chip is just the calendar glyph.
    expect(calendarGlyph(), findsOneWidget);
    expect(
      find.descendant(of: pickChip(), matching: find.byType(Text)),
      findsNothing,
    );
    await drainPendingTimers(tester);
  });

  testWidgets('the time chip opens the clock alone and keeps the date', (
    tester,
  ) async {
    await pumpAdd(tester);
    await tapChip(tester, yesterdayChip());

    await tapChip(tester, timeChip());
    expect(find.byType(TimePickerDialog), findsOneWidget);
    expect(find.byType(DatePickerDialog), findsNothing);

    // Type the time instead of dragging the dial.
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pump();
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '9');
    await tester.enterText(fields.at(1), '15');
    await tester.tap(find.text('AM'));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.descendant(of: timeChip(), matching: find.text('9:15 AM')),
      findsOneWidget,
    );
    expect(chosen(yesterdayChip()), findsOneWidget);
    expect(await saveAndRead(tester), DateTime(2026, 7, 14, 9, 15));
    await drainPendingTimers(tester);
  });

  testWidgets('a time set by hand survives tapping the day it is on', (
    tester,
  ) async {
    await pumpAdd(tester);
    await tapChip(tester, timeChip());
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pump();
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '7');
    await tester.enterText(fields.at(1), '05');
    await tester.tap(find.text('PM'));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(of: timeChip(), matching: find.text('7:05 PM')),
      findsOneWidget,
    );

    await tapChip(tester, todayChip()); // already on Today
    expect(
      find.descendant(of: timeChip(), matching: find.text('7:05 PM')),
      findsOneWidget,
    );
    expect(await saveAndRead(tester), DateTime(2026, 7, 15, 19, 5));
    await drainPendingTimers(tester);
  });

  testWidgets('Save & add another goes back to Today', (tester) async {
    await pumpAdd(tester);
    await tapChip(tester, yesterdayChip());

    await tester.enterText(
      find.byKey(const ValueKey('add-amount-field')),
      '10',
    );
    await tester.tap(
      find.byKey(const ValueKey('add-save-and-add-another-btn')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(chosen(todayChip()), findsOneWidget);
    expect(chosen(yesterdayChip()), findsNothing);
    await drainPendingTimers(tester);
  });

  group('editing', () {
    Future<Transaction> stored(DateTime at) async {
      final food = (await db.categoryRepository.getAll()).first.id;
      final id = await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 48000,
          type: TransactionType.expense,
          categoryId: food,
          occurredAt: at,
        ),
      );
      return (await db.transactionRepository.getById(id))!;
    }

    testWidgets('an older entry shows its own date and time', (tester) async {
      await pumpAdd(tester, editing: await stored(DateTime(2026, 7, 1, 8, 5)));

      expect(chosen(todayChip()), findsNothing);
      expect(chosen(yesterdayChip()), findsNothing);
      expect(
        find.descendant(of: pickChip(), matching: find.text('1 Jul')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: timeChip(), matching: find.text('8:05 AM')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final saved = (await db.transactionRepository.getAll()).single;
      expect(saved.occurredAt, DateTime(2026, 7, 1, 8, 5)); // untouched
      await drainPendingTimers(tester);
    });

    testWidgets('yesterday\'s entry keeps its time when Yesterday is tapped', (
      tester,
    ) async {
      await pumpAdd(
        tester,
        editing: await stored(DateTime(2026, 7, 14, 21, 40)),
      );
      expect(chosen(yesterdayChip()), findsOneWidget);

      await tapChip(tester, yesterdayChip());
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        (await db.transactionRepository.getAll()).single.occurredAt,
        DateTime(2026, 7, 14, 21, 40),
      );
      await drainPendingTimers(tester);
    });

    testWidgets('an entry from before 2020 can still open the calendar', (
      tester,
    ) async {
      await pumpAdd(tester, editing: await stored(DateTime(2018, 3, 9, 10, 0)));
      expect(
        find.descendant(of: pickChip(), matching: find.text('9 Mar')),
        findsOneWidget,
      );

      await tapChip(tester, pickChip());
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await drainPendingTimers(tester);
    });
  });

  testWidgets('on a narrow phone the time wraps and nothing overflows', (
    tester,
  ) async {
    await pumpAdd(tester, widthDp: 320);

    expect(tester.takeException(), isNull);
    for (final f in [todayChip(), yesterdayChip(), pickChip(), timeChip()]) {
      expect(f, findsOneWidget);
      expect(tester.getRect(f).right, lessThanOrEqualTo(320));
    }

    await drainPendingTimers(tester);
  });

  testWidgets('chips are 48dp targets with spoken labels', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpAdd(tester);

    for (final chip in [todayChip(), yesterdayChip(), pickChip(), timeChip()]) {
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(chip).width, greaterThanOrEqualTo(48));
    }
    expect(find.bySemanticsLabel('Today'), findsOneWidget);
    expect(find.bySemanticsLabel('Yesterday'), findsOneWidget);
    expect(find.bySemanticsLabel('Pick date'), findsOneWidget);
    expect(find.bySemanticsLabel('Time, 12:30 PM'), findsOneWidget);

    await tapChip(tester, yesterdayChip());
    await tapChip(tester, pickChip());
    await pickDay(tester, 3);
    expect(find.bySemanticsLabel('Pick date, 3 Jul'), findsOneWidget);

    semantics.dispose();
    await drainPendingTimers(tester);
  });
}
