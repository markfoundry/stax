import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stax/utils/app_info.dart';

void main() {
  test('kAppVersion matches pubspec.yaml', () {
    final line = File(
      'pubspec.yaml',
    ).readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final version = line.split(':').last.trim().split('+').first;

    expect(kAppVersion, version);
  });
}
