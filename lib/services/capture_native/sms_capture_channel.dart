import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Dart side of the native SMS capture channel
/// (android/app/src/main/kotlin/in/stax/stax/sms/SmsCaptureChannel.kt).
///
/// Off Android (web included) every call is a no-op returning false, 0 or an
/// empty list, so callers need no platform checks. Entries are maps with keys
/// sender (String), body (String), receivedAtMs (int); core converts them via
/// RawSms.fromMap.
class SmsCaptureChannel {
  const SmsCaptureChannel([this._channel = const MethodChannel(name)]);

  static const name = 'in.stax.stax/sms_capture';
  final MethodChannel _channel;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Mirrors the Settings opt-in flag natively; false also wipes the queue.
  /// Re-assert it on app start so native and Drift never drift apart.
  Future<void> setEnabled(bool enabled) => _call<void>('setEnabled', enabled);

  Future<bool> isEnabled() => _flag('isEnabled');
  Future<bool> hasReceivePermission() => _flag('hasReceivePermission');
  Future<bool> requestReceivePermission() => _flag('requestReceivePermission');
  Future<bool> hasReadPermission() => _flag('hasReadPermission');
  Future<bool> requestReadPermission() => _flag('requestReadPermission');

  /// Opens this app's system App info page (to grant SMS there).
  Future<void> openAppSettings() => _call<void>('openAppSettings');

  Future<int> queueSize() async => await _call<int>('queueSize') ?? 0;

  /// Returns every queued SMS without removing any.
  Future<List<Map<String, Object?>>> peekQueue() => _list('peekQueue');

  /// Removes [entries] (as returned by [peekQueue]) from the native queue.
  /// Call only once they are safely stored.
  Future<void> ackQueue(List<Map<String, Object?>> entries) =>
      _call<void>('ackQueue', entries);

  /// Inbox SMS received at or after [sinceMs] from alphanumeric senders with a
  /// rupee amount. Throws PlatformException(code: NO_PERMISSION) without
  /// READ_SMS.
  Future<List<Map<String, Object?>>> readInbox(int sinceMs) =>
      _list('readInbox', sinceMs);

  Future<bool> _flag(String method) async => await _call<bool>(method) ?? false;

  Future<List<Map<String, Object?>>> _list(String method, [Object? arg]) async {
    final raw = await _call<List<Object?>>(method, arg);
    return [
      for (final m in raw ?? const []) Map<String, Object?>.from(m! as Map),
    ];
  }

  Future<T?> _call<T>(String method, [Object? arg]) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arg);
    } on MissingPluginException {
      return null;
    }
  }
}
