import 'package:flutter/material.dart';

/// Wraps a tappable child (nav item, save button, list row, category tile,
/// ...) with a subtle scale-down while a finger is down on it. Purely
/// visual - it observes raw pointer events via [Listener] rather than
/// competing for the tap gesture itself, so it layers on top of an
/// InkWell/GestureDetector's own `onTap` without ever double-firing it.
class PressableScale extends StatefulWidget {
  final Widget child;
  final double scale;

  const PressableScale({super.key, required this.child, this.scale = 0.96});

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
