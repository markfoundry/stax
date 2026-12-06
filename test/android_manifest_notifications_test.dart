// Bill reminders are scheduled notifications. flutter_local_notifications
// 16+ does not declare its receivers in its own manifest, so the app must;
// without them the alarm goes off and nothing is shown. Read the real file.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What is wrong with [manifest] for bill reminders; empty when nothing is.
/// Comments are stripped first: a receiver that has been commented out is
/// not declared.
List<String> reminderProblems(String manifest) {
  final xml = manifest.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  String? receiver(String name) => RegExp(
    '<receiver\\s[^>]*android:name="$name"[^>]*?(?:/>|>[\\s\\S]*?</receiver>)',
  ).firstMatch(xml)?.group(0);
  const plugin = 'com.dexterous.flutterlocalnotifications';
  final scheduled = receiver('$plugin.ScheduledNotificationReceiver');
  final boot = receiver('$plugin.ScheduledNotificationBootReceiver');
  return [
    if (scheduled == null) 'no ScheduledNotificationReceiver',
    if (boot == null)
      'no ScheduledNotificationBootReceiver'
    else if (!boot.contains('android.intent.action.BOOT_COMPLETED'))
      'the boot receiver does not listen for BOOT_COMPLETED',
    if (!xml.contains(
      '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"',
    ))
      'no RECEIVE_BOOT_COMPLETED permission',
    for (final r in [?scheduled, ?boot])
      if (!r.contains('android:exported="false"')) 'a receiver is exported',
  ];
}

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('the scheduled notification receivers and boot permission are '
      'declared', () {
    expect(reminderProblems(manifest), isEmpty);
  });

  test('the check fails when a piece is removed or commented out', () {
    const scheduled =
        r'<receiver android:name="[\w.]+\.ScheduledNotificationReceiver"[^>]*/>';
    final broken = {
      // Commented out is not declared.
      manifest.replaceFirstMapped(RegExp(scheduled), (m) => '<!-- ${m[0]} -->'):
          'no ScheduledNotificationReceiver',
      manifest.replaceFirst(
        '<action android:name="android.intent.action.BOOT_COMPLETED"/>',
        '',
      ): 'the boot receiver does not listen for BOOT_COMPLETED',
    };
    expect(broken, hasLength(2));
    broken.forEach((xml, problem) {
      expect(xml, isNot(manifest));
      expect(reminderProblems(xml), [problem]);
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
