// The CI workflow is the only thing that runs the guards on every change,
// so a few of its properties are pinned here.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final ci = File('.github/workflows/ci.yml').readAsStringSync();

  test('every action is pinned to a full commit, with its version noted', () {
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
  });

  test('it can only read the repository', () {
    expect(ci, contains('permissions:\n  contents: read\n'));
    expect(RegExp(r':\s*write\b').hasMatch(ci), isFalse);
  });

  test('it runs analyze, the format check, both test runs, the release '
      'build, the permission check and the Kotlin tests', () {
    for (final step in [
      'flutter analyze',
      'dart format --output=none --set-exit-if-changed lib test',
      'run: flutter test\n',
      'flutter test --dart-define=STAX_SMS_CAPTURE=true',
      'flutter build apk --release',
      'tool/check_release_permissions.sh build/app/outputs/flutter-apk/',
      './gradlew :app:testDebugUnitTest',
    ]) {
      expect(ci, contains(step), reason: step);
    }
  });

  test('the Flutter version CI installs is the one pubspec.yaml pins', () {
    expect(ci, contains('flutter-version-file: pubspec.yaml'));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      RegExp(r'^  flutter: \d+\.\d+\.\d+$', multiLine: true).hasMatch(pubspec),
      isTrue,
    );
  });

  test('the permission check refuses SMS and INTERNET', () {
    final script = File('tool/check_release_permissions.sh').readAsStringSync();
    expect(script, contains('android.permission.INTERNET'));
    expect(script, contains('SMS permission declared'));
    expect(script, contains('ScheduledNotificationBootReceiver'));
  });
}
