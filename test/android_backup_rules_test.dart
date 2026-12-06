// What Android may copy off the phone, read from the rules file itself.
// The privacy policy says: nothing to the cloud, and a phone-to-phone
// transfer carries only small preferences, never the history.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final rules = File(
    'android/app/src/main/res/xml/data_extraction_rules.xml',
  ).readAsStringSync().replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

  String section(String name) =>
      RegExp('<$name>([\\s\\S]*?)</$name>').firstMatch(rules)!.group(1)!;

  Set<String> domains(String xml, String tag) => {
    for (final m in RegExp('<$tag\\s+domain="([a-z]+)"').allMatches(xml))
      m.group(1)!,
  };

  test('cloud backup excludes every domain and includes none', () {
    final cloud = section('cloud-backup');
    expect(domains(cloud, 'exclude'), {
      'root',
      'file',
      'database',
      'sharedpref',
      'external',
    });
    expect(domains(cloud, 'include'), isEmpty);
  });

  test('a phone-to-phone transfer copies shared preferences only', () {
    final transfer = section('device-transfer');
    // The database, receipts/ and backups/ are in app_flutter ("root").
    expect(domains(transfer, 'include'), {'sharedpref'});
    expect(transfer, isNot(contains('app_flutter')));
    expect(transfer, contains('stax_sms_capture.xml'));
  });

  test('the manifest turns auto backup off and points at the rules', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    expect(manifest, isNot(contains('fullBackupContent')));
  });

  test('the policy and the form describe the same transfer', () {
    final policy = File('docs/play/privacy-policy.md').readAsStringSync();
    final form = File('docs/play/data-safety.md').readAsStringSync();
    expect(
      policy,
      contains('receipt\nphotos and safety copies are not copied'),
    );
    expect(form, contains('copies shared preferences only'));
    expect(policy, isNot(contains('widen what Erase removes')));
  });
}
