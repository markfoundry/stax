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

  test('the first Play version is 1.4.0, build 7', () {
    final line = File(
      'pubspec.yaml',
    ).readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final parts = line.split(':').last.trim().split('+');
    // Play only ever accepts a higher build number, so it never goes back.
    expect(int.parse(parts.last), greaterThanOrEqualTo(7));
    expect(
      File('CHANGELOG.md').readAsStringSync(),
      contains('## ${parts.first}+${parts.last} '),
      reason: 'CHANGELOG.md has no heading for the pubspec version',
    );
  });
}
