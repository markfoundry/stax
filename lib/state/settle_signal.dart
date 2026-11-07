import 'package:flutter/foundation.dart';

/// Shell-to-Home handoff for The Settle. The shell calls [hold] before it
/// pushes Add, so Home keeps showing the old month while the route is up,
/// then [release] after the pop: `settle: true` (a new save) plays the
/// settle from the held values, otherwise Home jumps to the new ones.
class SettleSignal extends ChangeNotifier {
  bool _holding = false;
  int _plays = 0;

  bool get holding => _holding;

  /// Bumps once per settle to play.
  int get plays => _plays;

  void hold() {
    if (_holding) return;
    _holding = true;
    notifyListeners();
  }

  void release({required bool settle}) {
    if (!_holding) return;
    _holding = false;
    if (settle) _plays++;
    notifyListeners();
  }
}
