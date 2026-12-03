import 'package:flutter/material.dart';

/// Keeps the enclosing route open while [blocked] (a save is in flight), so a
/// write can't land after the screen it came from is gone.
///
/// Back and a scrim tap both go through `Navigator.maybePop`, which the
/// [PopScope] vetoes. A bottom sheet's swipe-down pops directly instead, and
/// `enableDrag` is fixed when the sheet opens, so while blocked a no-op
/// vertical drag recognizer claims the gesture before the sheet's own.
///
/// Not covered: with `showDragHandle` the handle strip is drawn by the sheet
/// itself, outside this widget, and a swipe on it (or its "dismiss" semantic
/// action) still closes the sheet. That is safe here: each save is one
/// atomic write that lands whole, and the callers' `mounted` checks keep the
/// tail of the save off the closed route.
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
