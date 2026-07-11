import 'package:flutter/material.dart';

/// Web has no OS-level share sheet to receive an intent from, and
/// `package:receive_sharing_intent`'s own dart:io-using helpers in this
/// feature (see receipt_image_store.dart) would break `flutter build web` -
/// see share_intent_service_io.dart for the real implementation this stands
/// in for on web, selected via share_intent_service.dart's conditional
/// export.
class ShareIntentService {
  final GlobalKey<NavigatorState> navigatorKey;

  ShareIntentService(this.navigatorKey);

  Future<void> start() async {}

  void dispose() {}
}
