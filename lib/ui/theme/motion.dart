import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Motion tokens. Money (figures, ring sweep, slab height, pace tick) only
/// ever uses the easing tokens, never an underdamped spring, so an amount
/// never reads higher than it is. Nothing loops.
abstract final class Motion {
  static const press = Duration(milliseconds: 100);
  static const pressCurve = Curves.easeOut;
  static const pressScale = 0.97;

  static const fast = Durations.short3; // 150ms: fades, reduced fallback
  static const short = Duration(milliseconds: 200);
  static const shortCurve = Easing.standardAccelerate;
  static const roll = Duration(milliseconds: 450);
  static const rollCurve = Easing.standardDecelerate;
  static const sweep = Duration(milliseconds: 800);
  static const sweepCurve = Easing.emphasizedDecelerate;

  /// Add button pop only (~240ms).
  static final springPop = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 800,
    ratio: 0.6,
  );

  /// Nav indicator and sheets (~260ms).
  static final springNav = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: 0.8,
  );

  /// True when the platform asks for reduced motion: values jump or use a
  /// [fast] fade, no slides. Haptics are kept.
  static bool reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [full] normally, [Duration.zero] under reduced motion.
  static Duration of(BuildContext context, Duration full) =>
      reduce(context) ? Duration.zero : full;
}

/// Fire-and-forget haptics. No-op on web (iOS Safari has no vibration API
/// and Android browsers are best-effort at most).
abstract final class Haptics {
  static void success() => _fire(HapticFeedback.successNotification);
  static void warning() => _fire(HapticFeedback.warningNotification);
  static void selection() => _fire(HapticFeedback.selectionClick);
  static void light() => _fire(HapticFeedback.lightImpact);

  static void _fire(Future<void> Function() haptic) {
    if (kIsWeb) return;
    haptic().catchError((Object _) {});
  }
}
