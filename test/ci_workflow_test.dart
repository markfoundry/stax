// The CI workflow is the only thing that runs the guards on every change,
// so a few of its properties are pinned here.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final ci = File('.github/workflows/ci.yml').readAsStringSync();

  test('actions are pinned to full commits, and it can only read the repo', () {
    final uses = RegExp(r'uses:\s*(\S+)(.*)').allMatches(ci).toList();
    expect(uses, isNotEmpty);
    for (final use in uses) {
      expect(
        RegExp(r'^[\w.-]+/[\w./-]+@[0-9a-f]{40}$').hasMatch(use.group(1)!),
        isTrue,
        reason: '${use.group(1)} is not pinned to a commit SHA',
      );
      expect(use.group(2), contains('# v'), reason: use.group(1));
    }
    expect(ci, contains('permissions:\n  contents: read\n'));
    expect(RegExp(r':\s*write\b').hasMatch(ci), isFalse);
  });

  test('CI pins one Flutter version; pubspec allows it or newer, and a '
      'hung test cannot stall the run', () {
    expect(ci, contains('flutter-version: 3.47.0'));
    expect(ci, contains('timeout-minutes: 20'));
    expect(ci, contains('run: flutter test --timeout 2m\n'));
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('  flutter: ">=3.47.0"\n'),
    );
  });
}
