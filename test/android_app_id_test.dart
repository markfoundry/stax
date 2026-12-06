// The Android application id (what Play and the phone know the app as) and
// the code namespace (where the Kotlin classes live) are different on
// purpose. This keeps the few places that must follow the application id in
// step with it. Same idea as app_info_test.dart: read the real files.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _gradle() => File('android/app/build.gradle.kts').readAsStringSync();

String _quoted(String source, String key) =>
    RegExp('$key = "([^"]+)"').firstMatch(source)!.group(1)!;

void main() {
  final applicationId = _quoted(_gradle(), 'applicationId');
  final namespace = _quoted(_gradle(), 'namespace');

  test('the Play application id is com.markfoundry.stax', () {
    expect(applicationId, 'com.markfoundry.stax');
  });

  test('Kotlin classes stay in the old namespace', () {
    expect(namespace, 'in.stax.stax');
    expect(
      File(
        'android/app/src/main/kotlin/in/stax/stax/MainActivity.kt',
      ).existsSync(),
      isTrue,
    );
  });

  test('app shortcuts target the application id and the namespaced class', () {
    final xml = File(
      'android/app/src/main/res/xml/shortcuts.xml',
    ).readAsStringSync();
    final packages = RegExp(
      r'android:targetPackage="([^"]+)"',
    ).allMatches(xml).map((m) => m.group(1)).toList();
    final classes = RegExp(
      r'android:targetClass="([^"]+)"',
    ).allMatches(xml).map((m) => m.group(1)).toList();

    expect(packages, hasLength(2));
    expect(packages.toSet(), {applicationId});
    expect(classes.toSet(), {'$namespace.MainActivity'});
  });

  test("the app's own manifest components resolve under the namespace", () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final names = RegExp(
      r'<(?:activity|receiver|service|provider)\s+android:name="([^"]+)"',
    ).allMatches(manifest).map((m) => m.group(1)!);

    var checked = 0;
    for (final name in names) {
      // Plugin classes (com.dexterous..., io.flutter...) are named in full and
      // live in their own libraries; only the app's own ones are ours.
      if (!name.startsWith('.') && !name.startsWith('$namespace.')) continue;
      final cls = name.startsWith('.') ? '$namespace$name' : name;
      final path = 'android/app/src/main/kotlin/${cls.replaceAll('.', '/')}.kt';
      expect(File(path).existsSync(), isTrue, reason: '$name -> $path');
      checked++;
    }
    expect(checked, greaterThanOrEqualTo(8)); // MainActivity + 7 widgets
  });

  test(
    'widget code names providers by full class, never by application id',
    () {
      final source = File(
        'lib/services/home_widget_service_io.dart',
      ).readAsStringSync();
      expect(source, isNot(contains('androidName:')));
      expect(source, contains('qualifiedAndroidName:'));
    },
  );
}
