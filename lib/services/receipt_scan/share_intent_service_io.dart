import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/ui/screens/add/add_screen.dart';

import 'parsed_receipt.dart';
import 'receipt_draft_builder.dart';

/// Listens for content shared into Stax from the Android share sheet (a
/// receipt image, or plain text from a UPI/payments app) and routes it to a
/// prefilled Add screen. There's no OCR anymore - a shared image can't be
/// auto-read, so it degrades to a manual entry with the image attached.
/// Wired once from main.dart with the app's navigator key, since the
/// cold-start case fires before any screen's own context exists yet.
class ShareIntentService {
  final GlobalKey<NavigatorState> navigatorKey;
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
      // No OCR - parse the image's file name (Google Pay etc. put the amount
      // and payer there). The draft points at the shared file where it is;
      // the Add screen copies it into the app only if the user saves, so a
      // cancelled share leaves nothing behind.
      SharedMediaType.image => buildDraftFromImageName(
        shared.path,
        source: TransactionSource.share,
        receiptPath: shared.path,
      ),
      // Video/file/url shares aren't a receipt - nothing to prefill.
      _ => null,
    };
    if (draft != null) await _pushAddScreen(draft);
  }

  Future<void> _pushAddScreen(ParsedReceipt draft) async {
    final navigator = await _readyNavigator();
    navigator?.push(
      MaterialPageRoute(builder: (_) => AddScreen(prefill: draft)),
    );
  }

  /// Waits one frame for the navigator to attach on a cold start (the first
  /// frame may not have done so yet) rather than silently dropping the
  /// share.
  Future<NavigatorState?> _readyNavigator() async {
    var navigator = navigatorKey.currentState;
    if (navigator == null) {
      await SchedulerBinding.instance.endOfFrame;
      navigator = navigatorKey.currentState;
    }
    return navigator;
  }
}
