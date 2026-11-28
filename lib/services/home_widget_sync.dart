import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';

import '../data/local/app_database.dart';

/// Signals "something a home widget shows may have changed": a write to the
/// transactions (any month), budgets or categories table. Loads no rows, so
/// it stays cheap however many transactions exist, and a CSV import's burst
/// of writes arrives as a burst of signals for the scheduler to coalesce.
///
/// Settings are left out on purpose (a theme change would resync for
/// nothing); currency and month-start changes poke the scheduler directly.
Stream<void> widgetChangeSignals(AppDatabase db) => db
    .tableUpdates(
      TableUpdateQuery.onAllTables([db.transactions, db.budgets, db.categories]),
    )
    .map((_) {});

/// Debounces and serializes home-widget syncs.
///
/// Every trigger (a change signal, a [poke] from app resume, a month
/// rollover or a settings change) lands here and becomes at most one [sync]
/// run after [debounce] of quiet. Runs never overlap: a sync reads, awaits,
/// then writes, so two in flight could finish out of order and leave the
/// older numbers last. A trigger that arrives mid-run queues exactly one
/// follow-up instead.
class HomeWidgetSyncScheduler {
  HomeWidgetSyncScheduler({
    required Future<void> Function() sync,
    Stream<void>? changes,
    this.debounce = const Duration(milliseconds: 400),
  }) : _sync = sync {
    _subscription = changes?.listen((_) => poke());
  }

  final Future<void> Function() _sync;
  final Duration debounce;

  StreamSubscription<void>? _subscription;
  Timer? _timer;
  bool _running = false;
  bool _dirty = false;
  bool _disposed = false;

  /// Schedules a sync [debounce] from now, restarting the wait if one is
  /// already pending.
  void poke() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(debounce, _run);
  }

  Future<void> _run() async {
    if (_disposed) return;
    if (_running) {
      _dirty = true;
      return;
    }
    _running = true;
    try {
      do {
        _dirty = false;
        try {
          await _sync();
        } on Object catch (e) {
          debugPrint('HomeWidgetSyncScheduler: sync failed ($e)');
        }
      } while (_dirty && !_disposed);
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _subscription?.cancel();
    _subscription = null;
  }
}
