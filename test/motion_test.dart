import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/motion.dart';

void main() {
  Future<({bool reduce, Duration roll})> probe(WidgetTester tester) async {
    late bool reduce;
    late Duration roll;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            reduce = Motion.reduce(context);
            roll = Motion.of(context, Motion.roll);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return (reduce: reduce, roll: roll);
  }

  testWidgets('reduce follows the platform disableAnimations flag', (
    tester,
  ) async {
    expect((await probe(tester)).reduce, isFalse);
    expect((await probe(tester)).roll, Motion.roll);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final reduced = await probe(tester);
    expect(reduced.reduce, isTrue);
    expect(reduced.roll, Duration.zero);
  });

  testWidgets('money tokens never overshoot', (tester) async {
    for (final curve in [Motion.rollCurve, Motion.sweepCurve]) {
      for (var t = 0.0; t <= 1.0; t += 0.05) {
        expect(curve.transform(t), lessThanOrEqualTo(1.0));
      }
    }
  });

  testWidgets('haptics map to the platform calls without throwing', (
    tester,
  ) async {
    final calls = <String?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.arguments as String?);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    Haptics.success();
    Haptics.warning();
    Haptics.error();
    Haptics.selection();
    Haptics.light();
    Haptics.medium();
    await tester.pump();

    expect(calls, [
      'HapticFeedbackType.successNotification',
      'HapticFeedbackType.warningNotification',
      'HapticFeedbackType.errorNotification',
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
    ]);
  });
}
