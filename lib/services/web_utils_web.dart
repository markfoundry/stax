// The web build still uses dart:html; moving to package:web is its own job.
// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

bool get isIosSafari {
  final ua = html.window.navigator.userAgent.toLowerCase();
  final isIos =
      ua.contains('iphone') || ua.contains('ipad') || ua.contains('ipod');
  // Exclude Chrome for iOS (CriOS) and Firefox for iOS (FxiOS)
  final isSafari =
      !ua.contains('crios') && !ua.contains('fxios') && !ua.contains('chrome');
  return isIos && isSafari;
}

bool get isStandalonePwa {
  // display-mode: standalone covers Chrome/Android installs too
  if (html.window.matchMedia('(display-mode: standalone)').matches) return true;
  // navigator.standalone is Safari-specific (iOS)
  final nav = html.window.navigator;
  // ignore: avoid_dynamic_calls
  return (nav as dynamic).standalone == true;
}
