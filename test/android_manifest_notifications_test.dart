// Bill reminders are scheduled notifications. flutter_local_notifications
// 16+ does not declare its receivers in its own manifest, so the app must;
// without them the alarm goes off and nothing is shown. Read the real file.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('the scheduled notification receivers are declared', () {
    expect(
      manifest,
      contains(
        'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver',
      ),
    );
    expect(
      manifest,
      contains(
        'com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver',
      ),
    );
    expect(manifest, contains('android.permission.RECEIVE_BOOT_COMPLETED'));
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
