import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/services/capture_native/sms_capture_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(SmsCaptureChannel.name);
  const sms = SmsCaptureChannel();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  final entry = <String, Object?>{
    'sender': 'AX-HDFCBK',
    'body': 'Rs 499.00 debited from a/c XX1234 to VPA swiggy@icici',
    'receivedAtMs': 1794144920072,
  };

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'peekQueue' || 'readInbox' => [entry],
        'queueSize' => 3,
        'setEnabled' || 'ackQueue' => null,
        _ => true,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('peekQueue, ackQueue and readInbox pass through', () async {
    expect(await sms.peekQueue(), [entry]);
    await sms.ackQueue([entry]);
    expect(await sms.readInbox(1794000000000), [entry]);
    expect(calls.map((c) => c.method), ['peekQueue', 'ackQueue', 'readInbox']);
    expect(calls[1].arguments, [entry]);
    expect(calls[2].arguments, 1794000000000);
  });

  test('setEnabled, flags and queueSize pass through', () async {
    await sms.setEnabled(true);
    expect(calls.single.arguments, true);
    expect(await sms.isEnabled(), isTrue);
    expect(await sms.hasReceivePermission(), isTrue);
    expect(await sms.requestReceivePermission(), isTrue);
    expect(await sms.hasReadPermission(), isTrue);
    expect(await sms.requestReadPermission(), isTrue);
    expect(await sms.queueSize(), 3);
  });

  test('readInbox surfaces a native permission error', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'NO_PERMISSION'),
    );
    expect(
      sms.readInbox(0),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'NO_PERMISSION'),
      ),
    );
  });

  test('missing native side falls back to defaults', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await sms.isEnabled(), isFalse);
    expect(await sms.queueSize(), 0);
    expect(await sms.peekQueue(), isEmpty);
  });

  test(
    'off Android every call is a no-op and never hits the channel',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        expect(sms.isSupported, isFalse);
        await sms.setEnabled(true);
        expect(await sms.requestReceivePermission(), isFalse);
        expect(await sms.queueSize(), 0);
        expect(await sms.peekQueue(), isEmpty);
        expect(await sms.readInbox(0), isEmpty);
        expect(calls, isEmpty);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
