// SMS capture is off in the first Google Play build (lib/utils/
// sms_capture_switch.dart). With the switch off no screen offers it, and rows
// an earlier build captured stay in the database. With it on (tests override
// the provider; a real build uses --dart-define=STAX_SMS_CAPTURE=true) the
// entry points are back. The last group keeps the Android side, which Dart
// cannot see, in step with the switch.

import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup/backup_format.dart';
import 'package:stax/services/backup/backup_restore_service.dart';
import 'package:stax/state/capture_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/platform_support.dart';
import 'package:stax/ui/screens/onboarding/onboarding_screen.dart';
import 'package:stax/ui/screens/pending/pending_screen.dart';
import 'package:stax/ui/screens/profile/profile_screen.dart';
import 'package:stax/ui/screens/settings/backup_flow.dart';
import 'package:stax/ui/screens/settings/settings_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/utils/sms_capture_switch.dart';

import 'backup_test_utils.dart';
import 'test_utils.dart';

// Tests marked `skip: !kSmsCapture` reach the SMS screens through the app's
// own gates, which are compiled in only with the define:
//   flutter test --dart-define=STAX_SMS_CAPTURE=true

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase(seed: true));
  tearDown(() => db.close());

  /// [smsCapture] null keeps the provider's own default, which is what a
  /// shipped build sees.
  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    bool? smsCapture,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          notificationsSupportedProvider.overrideWithValue(true),
          if (smsCapture != null)
            smsCaptureFeatureProvider.overrideWithValue(smsCapture),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: home),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  /// What an earlier build leaves behind: a waiting review row, an entry it
  /// auto-added and a learned merchant rule.
  Future<void> seedEarlierCapture() async {
    final categoryId = (await db.categoryRepository.getAll()).first.id;
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            amountPaise: 45000,
            type: TransactionType.expense,
            categoryId: categoryId,
            occurredAt: DateTime(2026, 11, 8, 10, 30),
            source: const Value(TransactionSource.sms),
          ),
        );
    await db
        .into(db.pendingCaptures)
        .insert(
          PendingCapturesCompanion.insert(
            fingerprint: 'fp-1',
            status: CaptureStatus.pending,
            sender: 'AX-TESTBK',
            amountPaise: 32000,
            type: TransactionType.expense,
            occurredAt: DateTime(2026, 11, 9, 9),
          ),
        );
    await db
        .into(db.merchantRules)
        .insert(
          MerchantRulesCompanion.insert(
            merchantKey: 'example shop',
            kind: MerchantRuleKind.category,
          ),
        );
  }

  group('switch off, as shipped to Play', () {
    test('the switch is on only when the define says exactly "true"', () {
      // Read the define a second way, so this can disagree with the switch:
      // a `defaultValue: true`, a renamed define or a hard-coded `true`
      // fails here in the default run (no define), and the define not
      // reaching the switch fails in the run that passes it.
      const define = String.fromEnvironment('STAX_SMS_CAPTURE');
      const expectOn = define == 'true';
      expect(kSmsCapture, expectOn, reason: 'define is "$define"');

      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(smsCaptureFeatureProvider), expectOn);
      expect(
        container.read(privacyTaglineProvider),
        expectOn
            ? 'On-device only · SMS opt-in · no account · no ads'
            : 'On-device only · no account · no ads',
      );
    });

    test('overriding the provider cannot turn SMS on in a build without '
        'the define', () {
      // The gates are `kSmsCapture && provider`, so the SMS screens are not
      // even compiled into a default build.
      final container = ProviderContainer(
        overrides: [smsCaptureFeatureProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(privacyTaglineProvider).contains('SMS'),
        kSmsCapture,
      );
    });

    test('a default build has the switch off', () {
      final source = File(
        'lib/utils/sms_capture_switch.dart',
      ).readAsStringSync();
      expect(source, contains("bool.fromEnvironment('STAX_SMS_CAPTURE')"));
      expect(source, isNot(contains('defaultValue: true')));
    });

    testWidgets('Settings has no Auto-capture and no SMS wording', (
      tester,
    ) async {
      await pump(tester, const SettingsScreen(), smsCapture: false);

      expect(find.byKey(const ValueKey('settings-auto-capture')), findsNothing);
      expect(find.text('Auto-capture'), findsNothing);
      expect(find.textContaining('SMS'), findsNothing);
      expect(find.text('On-device only · no account · no ads'), findsOneWidget);
      // The rest of the group is still there.
      expect(
        find.byKey(const ValueKey('settings-budget-alerts-switch')),
        findsOneWidget,
      );
      await drain(tester);
    });

    testWidgets('Profile footer has no SMS wording', (tester) async {
      await pump(tester, const ProfileScreen(), smsCapture: false);

      expect(find.textContaining('SMS'), findsNothing);
      expect(find.text('On-device only · no account · no ads'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('onboarding does not mention SMS', (tester) async {
      await pump(tester, const OnboardingScreen(), smsCapture: false);

      expect(find.textContaining('SMS'), findsNothing);
      expect(find.text('No account'), findsOneWidget);
      expect(find.text('Nothing uploaded'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the To review card stays hidden over waiting rows', (
      tester,
    ) async {
      await seedEarlierCapture();
      await pump(
        tester,
        const Scaffold(body: PendingReviewCard()),
        smsCapture: false,
      );

      expect(find.textContaining('to review'), findsNothing);
      expect(find.byType(InkWell), findsNothing);
      await drain(tester);
    });

    testWidgets('rows from an earlier build are untouched', (tester) async {
      await seedEarlierCapture();
      await pump(tester, const SettingsScreen(), smsCapture: false);
      await pump(
        tester,
        const Scaffold(body: PendingReviewCard()),
        smsCapture: false,
      );

      expect(await db.select(db.pendingCaptures).get(), hasLength(1));
      expect(await db.select(db.merchantRules).get(), hasLength(1));
      final sms = await (db.select(
        db.transactions,
      )..where((t) => t.source.equalsValue(TransactionSource.sms))).get();
      expect(sms, hasLength(1));
      await drain(tester);
    });

    test('a backup from an SMS-era build restores into this one', () async {
      // The owner's move from the old application id: back up in the old
      // app (queue rows, SMS-origin entries, merchant rules and all), restore
      // into a fresh install of the build that has no SMS.
      final old = openTestDatabase(seed: true);
      addTearDown(old.close);
      await populate(old);
      final bytes = await backupBytes(old);

      await const BackupRestoreService().restore(
        database: db,
        backup: BackupData.parse(bytes),
      );

      final sms = await (db.select(
        db.transactions,
      )..where((t) => t.source.equalsValue(TransactionSource.sms))).get();
      expect(sms, hasLength(1));
      expect(await db.transactionRepository.getAll(), hasLength(4));
      // The queue never travels; the learned rules and links do.
      expect(await db.select(db.pendingCaptures).get(), isEmpty);
      expect(await db.select(db.merchantRules).get(), hasLength(2));
      expect(await db.select(db.captureAccountLinks).get(), isNotEmpty);
      // Capture stays off on this phone.
      expect(
        (await db.settingsRepository.getSettings()).smsCaptureEnabled,
        isFalse,
      );
    });

    test('the restore confirm has no To review line', () async {
      await seedEarlierCapture();
      final backup = BackupData.parse(await backupBytes(db));
      expect(
        backupSummary(backup, mentionsReviewQueue: false),
        isNot(contains('To review')),
      );
      expect(
        backupSummary(backup, mentionsReviewQueue: true),
        contains('To review'),
      );
    });
  });

  group('switch on', () {
    testWidgets('Settings offers Auto-capture again', (tester) async {
      await pump(tester, const SettingsScreen(), smsCapture: true);

      expect(
        find.byKey(const ValueKey('settings-auto-capture')),
        findsOneWidget,
      );
      expect(
        find.text('On-device only · SMS opt-in · no account · no ads'),
        findsOneWidget,
      );
      await drain(tester);
    }, skip: !kSmsCapture);

    testWidgets('onboarding says SMS is opt-in', (tester) async {
      await pump(tester, const OnboardingScreen(), smsCapture: true);

      expect(find.text('SMS only if you opt in'), findsOneWidget);
      await drain(tester);
    }, skip: !kSmsCapture);

    testWidgets('the To review card shows the waiting rows', (tester) async {
      await seedEarlierCapture();
      await pump(
        tester,
        const Scaffold(body: PendingReviewCard()),
        smsCapture: true,
      );

      expect(find.text('1 to review'), findsOneWidget);
      await drain(tester);
    }, skip: !kSmsCapture);
  });

  group('Android side follows the switch', () {
    final smsEntry = RegExp(
      r'android\.permission\.(RECEIVE|READ|SEND)_SMS'
      r'|SmsCaptureReceiver|SmsDebugReceiver|SMS_RECEIVED',
    );

    test('the app manifests declare no SMS permission or receiver', () {
      for (final path in [
        'android/app/src/main/AndroidManifest.xml',
        'android/app/src/debug/AndroidManifest.xml',
        'android/app/src/profile/AndroidManifest.xml',
      ]) {
        expect(
          smsEntry.hasMatch(File(path).readAsStringSync()),
          isFalse,
          reason:
              '$path must not declare SMS; it belongs in android/sms_capture',
        );
      }
    });

    test('android/sms_capture holds the SMS manifest entries', () {
      final main = File(
        'android/sms_capture/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(main, contains('android.permission.RECEIVE_SMS'));
      expect(main, contains('android.permission.READ_SMS'));
      expect(main, contains('in.stax.stax.sms.SmsCaptureReceiver'));
    });

    test('no SMS code is in the folders a default build compiles', () {
      // Anything under src/main or src/nosms goes into every build.
      final smsCode = RegExp(
        r'READ_SMS|RECEIVE_SMS|Telephony|SMS_RECEIVED|stax\.sms\b'
        r'|SmsQueue|SmsInbox|SmsFilter|SmsCaptureReceiver|SmsCaptureChannel'
        r'|sms_capture',
      );
      var files = 0;
      for (final root in [
        'android/app/src/main/kotlin',
        'android/app/src/nosms/kotlin',
      ]) {
        for (final entry in Directory(root).listSync(recursive: true)) {
          if (entry is! File || !entry.path.endsWith('.kt')) continue;
          files++;
          final code = entry.readAsStringSync().replaceAll(
            RegExp(r'/\*[\s\S]*?\*/|//.*'),
            '',
          );
          expect(smsCode.hasMatch(code), isFalse, reason: entry.path);
        }
      }
      expect(files, greaterThan(5));
      expect(
        File(
          'android/app/src/nosms/kotlin/in/stax/stax/SmsCaptureBinding.kt',
        ).existsSync(),
        isTrue,
      );
    });

    test('Gradle compiles the SMS classes and keeps them only for the '
        'define', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(
        gradle,
        contains('if (smsCapture) "src/sms/kotlin" else "src/nosms/kotlin"'),
      );
      expect(
        gradle,
        contains('if (smsCapture) proguardFiles("proguard-sms.pro")'),
      );
      for (final file in [
        'SmsCaptureChannel',
        'SmsCaptureReceiver',
        'SmsInbox',
        'SmsQueue',
      ]) {
        expect(
          File(
            'android/app/src/sms/kotlin/in/stax/stax/sms/$file.kt',
          ).existsSync(),
          isTrue,
          reason: file,
        );
      }
      // The always-applied rules must not keep SMS classes alive.
      final rules = File(
        'android/app/proguard-rules.pro',
      ).readAsLinesSync().where((line) => line.trimLeft().startsWith('-keep'));
      expect(rules.where((line) => line.contains('sms')), isEmpty);
      expect(
        File('android/app/proguard-sms.pro').readAsStringSync(),
        contains('-keep class in.stax.stax.sms.**'),
      );
    });

    test('Gradle adds that module only for the same define as Dart', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('STAX_SMS_CAPTURE=true'));
      expect(gradle, contains('implementation(project(":sms_capture"))'));
      expect(
        File('android/settings.gradle.kts').readAsStringSync(),
        contains('include(":sms_capture")'),
      );
    });
  });
}
