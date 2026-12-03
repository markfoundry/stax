// Payee suggestions on the Add screen: a row of the user's own payees above
// the keyboard, and what tapping one fills in.

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/ui/screens/add/add_screen.dart';
import 'package:stax/ui/screens/add/category_chip_row.dart';
import 'package:stax/ui/theme/app_theme.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;
  late Map<String, int> ids;
  late Account cash;
  late Account upi;

  setUp(() async {
    db = openTestDatabase(seed: true);
    ids = {for (final c in await db.categoryRepository.getAll()) c.name: c.id};
    final accounts = await db.accountRepository.getAll();
    cash = accounts[0];
    upi = accounts[1];
  });

  tearDown(() => db.close());

  Future<void> log(
    String payee,
    String category, {
    required int daysAgo,
    Account? account,
    TransactionType type = TransactionType.expense,
  }) => db.transactionRepository.create(
    TransactionsCompanion.insert(
      amountPaise: 10000,
      type: type,
      categoryId: ids[category]!,
      accountId: Value(account?.id),
      payee: Value(payee),
      occurredAt: DateTime.now().subtract(Duration(days: daysAgo)),
    ),
  );

  /// Swiggy is the one used most, Uber the newest.
  Future<void> seedHistory() async {
    await log('Swiggy', 'Food & Dining', daysAgo: 9, account: cash);
    await log('Swiggy', 'Food & Dining', daysAgo: 8, account: cash);
    await log('Zomato', 'Food & Dining', daysAgo: 6);
    await log('Uber', 'Transport', daysAgo: 1, account: upi);
  }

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

  Finder payeeField() => find.byKey(const ValueKey('add-payee-field'));

  Finder suggestion(String payee) =>
      find.byKey(ValueKey('add-payee-suggestion-${payee.toLowerCase()}'));

  Finder anySuggestion() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('add-payee-suggestion-'),
  );

  /// Scrolls the form until [finder] shows, if it does not already, and lets
  /// the scroll finish: a list ignores taps while it is still moving.
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    if (finder.hitTestable().evaluate().isNotEmpty) return;
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> focusPayee(WidgetTester tester) async {
    await reveal(tester, payeeField());
    await tester.tap(payeeField());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> tapSuggestion(WidgetTester tester, String payee) async {
    await tester.tap(suggestion(payee));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Finder accountRow() => find.byKey(const ValueKey('add-account-row'));

  String payeeText(WidgetTester tester) =>
      tester.widget<TextField>(payeeField()).controller!.text;

  /// The category whose chip carries the check mark.
  String chosenCategory(WidgetTester tester) {
    final checks = find.descendant(
      of: find.byType(CategoryChipRow),
      matching: find.byIcon(Icons.check),
    );
    expect(checks, findsOneWidget);
    final chip = find.ancestor(
      of: checks,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.contains('-chip-'),
      ),
    );
    final id = int.parse(
      (chip.evaluate().first.widget.key! as ValueKey<String>).value
          .split('-')
          .last,
    );
    return ids.entries.firstWhere((e) => e.value == id).key;
  }

  Future<void> pickCategoryChip(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const ValueKey('add-category-more-chip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('add-category-sheet-grid')),
        matching: find.text(name),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> pickAccount(WidgetTester tester, String name) async {
    await reveal(tester, accountRow());
    await tester.tap(accountRow());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(ListTile, name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder accountValue(String name) =>
      find.descendant(of: accountRow(), matching: find.text(name));

  group('the row', () {
    testWidgets('shows only while the payee field is focused', (tester) async {
      await seedHistory();
      await pumpAdd(tester);
      expect(anySuggestion(), findsNothing);

      await focusPayee(tester);
      expect(anySuggestion(), findsNWidgets(3));

      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('add-note-field')));
      await tester.pump();
      expect(anySuggestion(), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('mixes the newest payee with the most used', (tester) async {
      await seedHistory();
      await pumpAdd(tester);
      await focusPayee(tester);

      double left(String payee) => tester.getTopLeft(suggestion(payee)).dx;
      // Newest (Uber), most used (Swiggy), then the rest.
      expect(left('Uber'), lessThan(left('Swiggy')));
      expect(left('Swiggy'), lessThan(left('Zomato')));

      await drainPendingTimers(tester);
    });

    testWidgets('narrows as the user types, ignoring case', (tester) async {
      await seedHistory();
      await pumpAdd(tester);
      await focusPayee(tester);

      await tester.enterText(payeeField(), 'SW');
      await tester.pump();
      expect(suggestion('Swiggy'), findsOneWidget);
      expect(suggestion('Uber'), findsNothing);
      expect(suggestion('Zomato'), findsNothing);

      await tester.enterText(payeeField(), 'o');
      await tester.pump();
      expect(suggestion('Zomato'), findsOneWidget); // contains
      expect(suggestion('Uber'), findsNothing);

      await tester.enterText(payeeField(), 'nobody');
      await tester.pump();
      expect(anySuggestion(), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('offers at most six', (tester) async {
      for (var i = 0; i < 9; i++) {
        await log('Shop $i', 'Shopping', daysAgo: i + 1);
      }
      await pumpAdd(tester);
      await focusPayee(tester);
      expect(anySuggestion(), findsNWidgets(6));

      await drainPendingTimers(tester);
    });

    testWidgets('is absent with no history, and Save is still there', (
      tester,
    ) async {
      await pumpAdd(tester);
      await focusPayee(tester);
      expect(anySuggestion(), findsNothing);
      expect(find.byKey(const ValueKey('add-save-btn')), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('has 48dp chips and spoken labels', (tester) async {
      final semantics = tester.ensureSemantics();
      await seedHistory();
      await pumpAdd(tester);
      await focusPayee(tester);

      for (final payee in ['Uber', 'Swiggy', 'Zomato']) {
        expect(
          tester.getSize(suggestion(payee)).height,
          greaterThanOrEqualTo(48),
        );
        expect(find.bySemanticsLabel('Use payee, $payee'), findsOneWidget);
      }
      semantics.dispose();
      await drainPendingTimers(tester);
    });

    testWidgets('lists the payees of the kind being entered', (tester) async {
      await seedHistory();
      await log('Acme Ltd', 'Income', daysAgo: 2, type: TransactionType.income);
      await pumpAdd(tester);

      await tester.tap(find.text('Income'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await focusPayee(tester);
      expect(suggestion('Acme Ltd'), findsOneWidget);
      expect(suggestion('Swiggy'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('survives a tap outside the field the way desktop and web '
        'treat one', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await seedHistory();
        await pumpAdd(tester);
        await focusPayee(tester);

        // Finger down, a frame, finger up: long enough for a field that
        // thinks it was tapped outside to drop focus and take the row away.
        final finger = await tester.startGesture(
          tester.getCenter(suggestion('Swiggy')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await finger.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(payeeText(tester), 'Swiggy');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await drainPendingTimers(tester);
    });
  });

  group('tapping a payee', () {
    testWidgets('fills the payee, category and account from its newest entry', (
      tester,
    ) async {
      await seedHistory();
      await pumpAdd(tester);
      // The default is Uber's, the newest entry.
      expect(chosenCategory(tester), 'Transport');

      await focusPayee(tester);
      await tapSuggestion(tester, 'Swiggy');

      expect(payeeText(tester), 'Swiggy');
      expect(chosenCategory(tester), 'Food & Dining');
      expect(accountValue(cash.name), findsOneWidget);
      // The keyboard stays: still typing in the payee field.
      expect(find.byKey(const ValueKey('add-save-btn')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('add-amount-field')),
        '250',
      );
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final saved = (await db.transactionRepository.getAll()).first;
      expect(saved.payee, 'Swiggy');
      expect(saved.categoryId, ids['Food & Dining']);
      expect(saved.accountId, cash.id);

      await drainPendingTimers(tester);
    });

    testWidgets('keeps a category the user picked, and still fills the '
        'account', (tester) async {
      await seedHistory();
      await pumpAdd(tester);
      await pickCategoryChip(tester, 'Shopping');

      await focusPayee(tester);
      await tapSuggestion(tester, 'Swiggy');

      expect(payeeText(tester), 'Swiggy');
      expect(chosenCategory(tester), 'Shopping');
      expect(accountValue(cash.name), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('keeps an account the user picked, and still fills the '
        'category', (tester) async {
      await seedHistory();
      await pumpAdd(tester);
      await pickAccount(tester, upi.name);

      await focusPayee(tester);
      await tapSuggestion(tester, 'Swiggy');

      expect(payeeText(tester), 'Swiggy');
      expect(chosenCategory(tester), 'Food & Dining');
      expect(accountValue(upi.name), findsOneWidget);
      expect(accountValue(cash.name), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('keeps both when the user picked both', (tester) async {
      await seedHistory();
      await pumpAdd(tester);
      await pickCategoryChip(tester, 'Bills');
      await pickAccount(tester, upi.name);

      await focusPayee(tester);
      await tapSuggestion(tester, 'Swiggy');

      expect(payeeText(tester), 'Swiggy');
      expect(chosenCategory(tester), 'Bills');
      expect(accountValue(upi.name), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('a second suggestion replaces the first one\'s fill', (
      tester,
    ) async {
      await seedHistory();
      await pumpAdd(tester);
      await focusPayee(tester);

      await tapSuggestion(tester, 'Swiggy');
      expect(chosenCategory(tester), 'Food & Dining');
      expect(accountValue(cash.name), findsOneWidget);

      await tester.enterText(payeeField(), '');
      await tester.pump();
      await tapSuggestion(tester, 'Uber');
      expect(payeeText(tester), 'Uber');
      expect(chosenCategory(tester), 'Transport');
      expect(accountValue(upi.name), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('leaves the account alone when that payee had none', (
      tester,
    ) async {
      await seedHistory();
      await pumpAdd(tester);
      await focusPayee(tester);

      await tapSuggestion(tester, 'Zomato');

      expect(chosenCategory(tester), 'Food & Dining');
      expect(accountValue('Add an account'), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('does not file under an archived category or account', (
      tester,
    ) async {
      await seedHistory();
      await db.categoryRepository.updateCategory(
        ids['Food & Dining']!,
        const CategoriesCompanion(archived: Value(true)),
      );
      await db.accountRepository.updateAccount(
        cash.id,
        const AccountsCompanion(archived: Value(true)),
      );
      await pumpAdd(tester);
      expect(chosenCategory(tester), 'Transport');

      await focusPayee(tester);
      await tapSuggestion(tester, 'Swiggy');

      expect(payeeText(tester), 'Swiggy');
      expect(chosenCategory(tester), 'Transport');
      expect(accountValue('Add an account'), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('on an edit only the payee changes', (tester) async {
      await seedHistory();
      final tx = (await db.transactionRepository.getAll()).first; // Uber
      await pumpAdd(tester, editing: tx);
      await focusPayee(tester);
      // The field starts as "Uber", which narrows the row to Uber.
      expect(suggestion('Uber'), findsOneWidget);
      expect(suggestion('Swiggy'), findsNothing);
      await tester.enterText(payeeField(), '');
      await tester.pump();

      await tapSuggestion(tester, 'Swiggy');

      expect(payeeText(tester), 'Swiggy');
      expect(
        find.byKey(ValueKey('add-selected-chip-${ids['Transport']}')),
        findsOneWidget,
      );
      expect(accountValue(upi.name), findsOneWidget);

      await drainPendingTimers(tester);
    });

    testWidgets('after Save & add another the next entry fills afresh', (
      tester,
    ) async {
      await seedHistory();
      await pumpAdd(tester);
      await pickCategoryChip(tester, 'Shopping');
      await tester.enterText(
        find.byKey(const ValueKey('add-amount-field')),
        '99',
      );
      await tester.tap(
        find.byKey(const ValueKey('add-save-and-add-another-btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(chosenCategory(tester), 'Shopping'); // carried over

      await focusPayee(tester);
      await tapSuggestion(tester, 'Swiggy');
      expect(chosenCategory(tester), 'Food & Dining'); // a default, so filled

      await drainPendingTimers(tester);
    });
  });
  group('the form rows', () {
    testWidgets('the payee row says what it is for, by the kind entered', (
      tester,
    ) async {
      await pumpAdd(tester);
      expect(find.text('New expense'), findsOneWidget);
      expect(find.text('Paid to (name or place)'), findsOneWidget);

      await tester.tap(find.text('Income'));
      await tester.pump();
      expect(find.text('New income'), findsOneWidget);
      expect(find.text('Received from (name or place)'), findsOneWidget);
      expect(find.text('Paid to (name or place)'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('typed rows read left to right and the note can wrap', (
      tester,
    ) async {
      await pumpAdd(tester);

      final payee = tester.widget<TextField>(payeeField());
      expect(payee.textAlign, TextAlign.start);
      expect(payee.maxLines, 1);

      final note = tester.widget<TextField>(
        find.byKey(const ValueKey('add-note-field')),
      );
      expect(note.textAlign, TextAlign.start);
      expect(note.maxLines, 3);
      expect(note.keyboardType, TextInputType.multiline);
      expect(find.text('Add a note'), findsOneWidget);
      expect(find.textContaining('optional'), findsNothing);

      await drainPendingTimers(tester);
    });

    testWidgets('the account row is named for a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpAdd(tester);

      expect(find.bySemanticsLabel('Account, Add an account'), findsOneWidget);

      semantics.dispose();
      await drainPendingTimers(tester);
    });
  });
  group('haptics', () {
    testWidgets('the Spend/Income segment ticks once per real change', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      await pumpAdd(tester);
      haptics.clear();

      await tester.tap(find.text('Spend')); // already chosen: no tick
      await tester.pump();
      expect(haptics, isEmpty);

      await tester.tap(find.text('Income'));
      await tester.pump();
      expect(haptics, ['selectionClick']);

      await tester.tap(find.text('Income'));
      await tester.pump();
      expect(haptics, ['selectionClick']);

      await drainPendingTimers(tester);
    });

    testWidgets('a refused Save warns, an accepted one reports success', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      await pumpAdd(tester);
      haptics.clear();

      await tester.tap(find.byKey(const ValueKey('add-save-btn'))); // no amount
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(haptics, ['warningNotification']);

      await tester.enterText(
        find.byKey(const ValueKey('add-amount-field')),
        '40',
      );
      haptics.clear();
      await tester.tap(find.byKey(const ValueKey('add-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(haptics, contains('successNotification'));

      await drainPendingTimers(tester);
    });
  });
}
