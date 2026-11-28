import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/currency_picker_sheet.dart';

void main() {
  testWidgets('a three-letter symbol like AED stays on one line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showCurrencyPickerSheet(context, selectedCode: 'INR'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The leading symbol, then the subtitle's code - same text twice.
    final symbol = find.text('AED').first;
    expect(find.text('AED'), findsNWidgets(2));
    // One 15px line is well under 24dp; a clipped symbol wraps to several.
    expect(tester.getSize(symbol).height, lessThan(24));
    expect(tester.takeException(), isNull);
  });
}
