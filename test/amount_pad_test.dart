import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/screens/add/amount_pad.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/amount_expression.dart';

void main() {
  final pressed = <String>[];
  var cleared = 0;
  var saves = 0;
  var saveAndAdds = 0;

  setUp(() {
    pressed.clear();
    cleared = 0;
    saves = 0;
    saveAndAdds = 0;
  });

  Future<void> pumpPad(
    WidgetTester tester, {
    bool saving = false,
    bool saved = false,
    bool withAddAnother = true,
    double width = 360,
    double height = 800,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.dark,
        home: Scaffold(
          bottomNavigationBar: Padding(
            padding: const EdgeInsets.all(12),
            child: AmountPad(
              onKey: pressed.add,
              onClear: () => cleared++,
              onSave: () => saves++,
              onSaveAndAddAnother: withAddAnother ? () => saveAndAdds++ : null,
              saving: saving,
              saved: saved,
            ),
          ),
        ),
      ),
    );
  }

  Finder key(String name) => find.byKey(ValueKey('add-pad-key-$name'));

  const everyKey = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', //
    'dot', 'plus', 'minus', 'times', 'divide', 'equals', 'backspace',
  ];

  testWidgets('every key is there', (tester) async {
    await pumpPad(tester);
    for (final name in everyKey) {
      expect(key(name), findsOneWidget, reason: name);
    }
    expect(find.byKey(const ValueKey('add-save-btn')), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('digits and the point send themselves', (tester) async {
    await pumpPad(tester);
    for (final digit in ['7', '0', '9', '3']) {
      await tester.tap(key(digit));
    }
    await tester.tap(key('dot'));
    expect(pressed, ['7', '0', '9', '3', '.']);
  });

  testWidgets('operators send the characters the evaluator reads', (
    tester,
  ) async {
    await pumpPad(tester);
    await tester.tap(key('plus'));
    await tester.tap(key('minus'));
    await tester.tap(key('times'));
    await tester.tap(key('divide'));
    await tester.tap(key('equals'));
    expect(pressed, [
      amountPlus,
      amountMinus,
      amountTimes,
      amountDivide,
      amountEqualsKey,
    ]);
    expect(pressed, ['+', '−', '×', '÷', '=']);
  });

  testWidgets('backspace taps once and clears when held', (tester) async {
    await pumpPad(tester);
    await tester.tap(key('backspace'));
    expect(pressed, [amountBackspace]);
    expect(cleared, 0);

    await tester.longPress(key('backspace'));
    expect(cleared, 1);
  });

  testWidgets('Save saves, and holding it saves and adds another', (
    tester,
  ) async {
    await pumpPad(tester);
    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    expect(saves, 1);
    expect(saveAndAdds, 0);

    await tester.longPress(find.byKey(const ValueKey('add-save-btn')));
    expect(saveAndAdds, 1);
    expect(saves, 1);
    expect(pressed, isEmpty);
  });

  testWidgets('holding Save without add-another is just a save', (
    tester,
  ) async {
    await pumpPad(tester, withAddAnother: false);
    await tester.longPress(find.byKey(const ValueKey('add-save-btn')));
    expect(saves, 1);
    expect(saveAndAdds, 0);
  });

  testWidgets('Save ignores presses while saving and shows progress', (
    tester,
  ) async {
    await pumpPad(tester, saving: true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Save'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    await tester.longPress(find.byKey(const ValueKey('add-save-btn')));
    expect(saves, 0);
    expect(saveAndAdds, 0);
  });

  testWidgets('Save shows a check once saved and stays shut', (tester) async {
    await pumpPad(tester, saved: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('add-save-done')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add-save-btn')));
    expect(saves, 0);
  });

  testWidgets('every key is a 48dp target, on a narrow and a short phone', (
    tester,
  ) async {
    for (final (width, height) in [(360.0, 800.0), (320.0, 600.0)]) {
      await pumpPad(tester, width: width, height: height);
      for (final name in everyKey) {
        final size = tester.getSize(key(name));
        expect(size.width, greaterThanOrEqualTo(48), reason: '$name @ $width');
        expect(size.height, greaterThanOrEqualTo(48), reason: '$name @ $width');
      }
      final save = tester.getSize(find.byKey(const ValueKey('add-save-btn')));
      expect(save.width, greaterThanOrEqualTo(48));
      expect(save.height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('the keys sit inside the pad and never overlap', (tester) async {
    await pumpPad(tester);
    final rects = [
      for (final name in everyKey) tester.getRect(key(name)),
      tester.getRect(find.byKey(const ValueKey('add-save-btn'))),
    ];
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(
          rects[i].overlaps(rects[j]),
          isFalse,
          reason: '${rects[i]} vs ${rects[j]}',
        );
      }
    }
    final pad = tester.getRect(find.byType(AmountPad));
    for (final rect in rects) {
      expect(pad.inflate(0.5).contains(rect.topLeft), isTrue);
      expect(pad.inflate(0.5).contains(rect.bottomRight), isTrue);
    }
  });

  for (final (themeName, theme) in [
    ('dark', AppTheme.dark),
    ('light', AppTheme.light),
  ]) {
    testWidgets('$themeName theme: every key label is readable on its key', (
      tester,
    ) async {
      await pumpPad(tester, theme: theme);

      double contrast(Color a, Color b) {
        final la = a.computeLuminance();
        final lb = b.computeLuminance();
        return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
      }

      Color keyColor(Finder key) => tester
          .widget<Material>(
            find.descendant(of: key, matching: find.byType(Material)).first,
          )
          .color!;

      for (final name in everyKey) {
        final k = key(name);
        final background = keyColor(k);
        final text = find.descendant(of: k, matching: find.byType(Text));
        final icon = find.descendant(of: k, matching: find.byType(Icon));
        if (text.evaluate().isNotEmpty) {
          expect(
            contrast(tester.widget<Text>(text).style!.color!, background),
            greaterThanOrEqualTo(4.5),
            reason: '$themeName $name',
          );
        } else {
          // A glyph with no text needs 3:1.
          expect(
            contrast(tester.widget<Icon>(icon).color!, background),
            greaterThanOrEqualTo(3.0),
            reason: '$themeName $name',
          );
        }
      }

      final save = find.byKey(const ValueKey('add-save-btn'));
      final saveBackground = tester
          .widget<Material>(
            find.ancestor(of: save, matching: find.byType(Material)).first,
          )
          .color!;
      expect(
        contrast(
          tester
              .widget<Text>(
                find.descendant(of: save, matching: find.byType(Text)),
              )
              .style!
              .color!,
          saveBackground,
        ),
        greaterThanOrEqualTo(4.5),
        reason: '$themeName Save',
      );
    });
  }

  testWidgets('keys have spoken labels', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPad(tester);

    for (final label in [
      '0',
      '7',
      '9',
      'Decimal point',
      'Plus',
      'Minus',
      'Multiply',
      'Divide',
      'Equals',
      'Backspace',
      'Save',
      'Amount keypad',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    handle.dispose();
  });

  testWidgets('a screen reader can activate a key', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPad(tester);

    tester.semantics.tap(find.semantics.byLabel('7'));
    tester.semantics.tap(find.semantics.byLabel('Save'));
    expect(pressed, ['7']);
    expect(saves, 1);
    handle.dispose();
  });
}
