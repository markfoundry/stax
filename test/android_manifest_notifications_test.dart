// Bill reminders are scheduled notifications. flutter_local_notifications
// 16+ does not declare its receivers in its own manifest, so the app must;
// without them the alarm goes off and nothing is shown. Read the real file.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The manifest as Android reads it: comments are not declarations, so a
/// receiver that has been commented out must count as missing.
String withoutComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

/// The `android:name` of every `<uses-permission>`.
Set<String> permissionsIn(String manifest) => {
  for (final m in RegExp(
    r'<uses-permission\s[^>]*android:name="([^"]+)"',
  ).allMatches(withoutComments(manifest)))
    m.group(1)!,
};

/// Every `<receiver>` element by its `android:name`, with the element's
/// whole text (attributes and intent filters) as the value.
Map<String, String> receiversIn(String manifest) => {
  for (final m in RegExp(
    r'<receiver\s[^>]*?(?:/>|>[\s\S]*?</receiver>)',
  ).allMatches(withoutComments(manifest)))
    RegExp(r'android:name="([^"]+)"').firstMatch(m.group(0)!)!.group(1)!: m
        .group(0)!,
};

const scheduledReceiver =
    'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver';
const bootReceiver =
    'com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver';
const bootPermission = 'android.permission.RECEIVE_BOOT_COMPLETED';

/// What is wrong with [manifest] for bill reminders; empty when nothing is.
List<String> reminderProblems(String manifest) {
  final receivers = receiversIn(manifest);
  final problems = <String>[];
  if (!receivers.containsKey(scheduledReceiver)) {
    problems.add('no ScheduledNotificationReceiver: reminders never show');
  }
  final boot = receivers[bootReceiver];
  if (boot == null) {
    problems.add('no ScheduledNotificationBootReceiver: lost on restart');
  } else if (!boot.contains('android.intent.action.BOOT_COMPLETED')) {
    problems.add('the boot receiver does not listen for BOOT_COMPLETED');
  }
  if (!permissionsIn(manifest).contains(bootPermission)) {
    problems.add('no RECEIVE_BOOT_COMPLETED permission');
  }
  for (final name in [scheduledReceiver, bootReceiver]) {
    if (receivers[name]?.contains('android:exported="false"') == false) {
      problems.add('$name must be exported="false"');
    }
  }
  return problems;
}

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('the scheduled notification receivers and boot permission are '
      'declared', () {
    expect(reminderProblems(manifest), isEmpty);
    expect(
      permissionsIn(manifest),
      contains('android.permission.POST_NOTIFICATIONS'),
    );
  });

  group('the check itself fails when a piece is missing', () {
    test('the scheduled receiver removed', () {
      final broken = manifest.replaceFirst(
        RegExp('<receiver android:name="$scheduledReceiver"[^>]*/>'),
        '',
      );
      expect(broken, isNot(manifest));
      expect(reminderProblems(broken).single, contains('never show'));
    });

    test('the scheduled receiver commented out', () {
      final broken = manifest.replaceFirstMapped(
        RegExp('<receiver android:name="$scheduledReceiver"[^>]*/>'),
        (m) => '<!-- ${m.group(0)} -->',
      );
      expect(reminderProblems(broken).single, contains('never show'));
    });

    test('the boot receiver removed', () {
      final broken = manifest.replaceFirst(
        RegExp('<receiver android:name="$bootReceiver"[\\s\\S]*?</receiver>'),
        '',
      );
      expect(broken, isNot(manifest));
      expect(reminderProblems(broken).single, contains('lost on restart'));
    });

    test('the boot permission removed', () {
      final broken = manifest.replaceFirst(
        '<uses-permission android:name="$bootPermission"/>',
        '',
      );
      expect(broken, isNot(manifest));
      expect(
        reminderProblems(broken).single,
        contains('RECEIVE_BOOT_COMPLETED'),
      );
    });

    test('the boot receiver without its BOOT_COMPLETED action', () {
      final broken = manifest.replaceFirst(
        '<action android:name="android.intent.action.BOOT_COMPLETED"/>',
        '',
      );
      expect(reminderProblems(broken).single, contains('BOOT_COMPLETED'));
    });
  });

  test('the release app asks for no internet permission', () {
    for (final path in [
      'android/app/src/main/AndroidManifest.xml',
      'android/sms_capture/src/main/AndroidManifest.xml',
    ]) {
      expect(
        File(path).readAsStringSync(),
        isNot(contains('android.permission.INTERNET')),
        reason: path,
      );
    }
  });
}
