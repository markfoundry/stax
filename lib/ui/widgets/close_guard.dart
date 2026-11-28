import 'package:flutter/material.dart';

/// Keeps the enclosing route open while [blocked] (a save is in flight), so a
/// write can't land after the screen it came from is gone.
///
/// Back and a scrim tap both go through `Navigator.maybePop`, which the
/// [PopScope] vetoes. A bottom sheet's swipe-down pops directly instead, and
/// `enableDrag` is fixed when the sheet opens, so while blocked a no-op
/// vertical drag recognizer claims the gesture before the sheet's own.
class CloseGuard extends StatelessWidget {
  final bool blocked;
  final Widget child;

  const CloseGuard({super.key, required this.blocked, required this.child});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !blocked,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: blocked ? (_) {} : null,
        child: child,
      ),
    );
  }
}
