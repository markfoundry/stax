import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/utils/greeting.dart';

void main() {
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 11, 28, hour, minute);

  group('greetingFor without a name', () {
    test('morning runs 05:00 to 11:59', () {
      expect(greetingFor(at(5)), 'Good morning');
      expect(greetingFor(at(9, 30)), 'Good morning');
      expect(greetingFor(at(11, 59)), 'Good morning');
    });

    test('afternoon runs 12:00 to 16:59', () {
      expect(greetingFor(at(12)), 'Good afternoon');
      expect(greetingFor(at(16, 59)), 'Good afternoon');
    });

    test('evening runs from 17:00 through the small hours', () {
      expect(greetingFor(at(17)), 'Good evening');
      expect(greetingFor(at(23, 59)), 'Good evening');
      expect(greetingFor(at(0)), 'Good evening');
      expect(greetingFor(at(4, 59)), 'Good evening');
    });

    test('a blank name counts as no name', () {
      expect(greetingFor(at(9), name: ''), 'Good morning');
      expect(greetingFor(at(9), name: '   '), 'Good morning');
      expect(greetingFor(at(9), name: null), 'Good morning');
    });
  });

  group('greetingFor with a name', () {
    test('keeps "Hi, name" at any hour', () {
      for (final hour in [0, 8, 13, 20]) {
        expect(greetingFor(at(hour), name: 'Asha'), 'Hi, Asha');
      }
    });

    test('trims the name', () {
      expect(greetingFor(at(8), name: '  Asha '), 'Hi, Asha');
    });
  });
}
