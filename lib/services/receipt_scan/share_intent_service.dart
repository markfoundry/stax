import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/ui/screens/add/add_screen.dart';

import 'ocr_service.dart';
import 'parsed_receipt.dart';
import 'receipt_draft_builder.dart';

/// Listens for content shared into Stax from the Android share sheet (a
/// receipt image, or plain text from a UPI/payments app) and routes it to a
/// prefilled Add screen. Wired once from main.dart with the app's navigator
/// key, since the cold-start case fires before any screen's own context
/// exists yet.
class ShareIntentService {
  final GlobalKey<NavigatorState> navigatorKey;
  final OcrService _ocr = OcrService();
  StreamSubscription<List<SharedMediaFile>>? _subscription;

  ShareIntentService(this.navigatorKey);

  /// Handles a cold-start share (the app was launched *by* the share) and
  /// keeps listening for warm-start shares (the app was already running)
  /// for as long as the app lives.
  Future<void> start() async {
    final initial = await ReceiveSharingIntent.instance.getInitialMedia();
    if (initial.isNotEmpty) {
      await _handle(initial);
      // Consumed - don't let a later getInitialMedia() call (e.g. a hot
      // restart during dev) replay the same share.
      await ReceiveSharingIntent.instance.reset();
    }

    _subscription = ReceiveSharingIntent.instance.getMediaStream().listen((
      media,
    ) {
      if (media.isNotEmpty) unawaited(_handle(media));
    });
  }

  void dispose() => unawaited(_subscription?.cancel());

  Future<void> _handle(List<SharedMediaFile> media) async {
    final shared = media.first;
    final draft = switch (shared.type) {
      SharedMediaType.text => buildDraftFromText(
        shared.path,
        source: TransactionSource.share,
      ),
      SharedMediaType.image => await buildDraftFromImage(
        shared.path,
        ocr: _ocr,
        source: TransactionSource.share,
      ),
      // Video/file/url shares aren't a receipt - nothing to prefill.
      _ => null,
    };
    if (draft != null) await _pushAddScreen(draft);
  }

  Future<void> _pushAddScreen(ParsedReceipt draft) async {
    var navigator = navigatorKey.currentState;
    if (navigator == null) {
      // Cold start: the first frame may not have attached the navigator
      // yet - wait for it once rather than silently dropping the share.
      await SchedulerBinding.instance.endOfFrame;
      navigator = navigatorKey.currentState;
    }
    navigator?.push(
      MaterialPageRoute(builder: (_) => AddScreen(prefill: draft)),
    );
  }
}
