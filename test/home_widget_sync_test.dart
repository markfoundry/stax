import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/home_widget_sync.dart';

import 'test_utils.dart';

const _debounce = Duration(milliseconds: 25);
const _settle = Duration(milliseconds: 120);

void main() {
  group('HomeWidgetSyncScheduler', () {
    late int syncs;
    late StreamController<void> changes;
    late HomeWidgetSyncScheduler scheduler;

    setUp(() {
      syncs = 0;
      changes = StreamController<void>.broadcast();
      scheduler = HomeWidgetSyncScheduler(
        sync: () async => syncs++,
        changes: changes.stream,
        debounce: _debounce,
      );
    });

    tearDown(() async {
      scheduler.dispose();
      await changes.close();
    });

    test('a burst of pokes and changes runs one sync', () async {
      for (var i = 0; i < 5; i++) {
        scheduler.poke();
        changes.add(null);
      }
      expect(syncs, 0);

      await Future<void>.delayed(_settle);
      expect(syncs, 1);
    });

    test('a later change runs another sync', () async {
      changes.add(null);
      await Future<void>.delayed(_settle);
      changes.add(null);
      await Future<void>.delayed(_settle);
      expect(syncs, 2);
    });

    test('a poke during a running sync runs exactly one follow-up, never '
        'two at once', () async {
      var running = 0;
      var maxRunning = 0;
      var runs = 0;
      final gate = Completer<void>();
      final slow = HomeWidgetSyncScheduler(
        sync: () async {
          runs++;
          running++;
          if (running > maxRunning) maxRunning = running;
          if (runs == 1) await gate.future;
          running--;
        },
        debounce: _debounce,
      );
      addTearDown(slow.dispose);

      slow.poke();
      await Future<void>.delayed(_settle);
      expect(runs, 1);

      // First sync is still in flight: pile several pokes on top of it.
      for (var i = 0; i < 4; i++) {
        slow.poke();
        await Future<void>.delayed(_debounce * 2);
      }
      expect(runs, 1);

      gate.complete();
      await Future<void>.delayed(_settle);
      expect(runs, 2);
      expect(maxRunning, 1);
    });

    test('dispose cancels a pending sync and ignores later changes', () async {
      scheduler.poke();
      scheduler.dispose();
      changes.add(null);
      scheduler.poke();

      await Future<void>.delayed(_settle);
      expect(syncs, 0);
    });

    test('dispose mid-sync does not start the follow-up', () async {
      var runs = 0;
      final gate = Completer<void>();
      final s = HomeWidgetSyncScheduler(
        sync: () async {
          runs++;
          await gate.future;
        },
        debounce: _debounce,
      );

      s.poke();
      await Future<void>.delayed(_settle);
      s.poke();
      await Future<void>.delayed(_settle);
      s.dispose();
      gate.complete();

      await Future<void>.delayed(_settle);
      expect(runs, 1);
    });

    test('a throwing sync does not stop later syncs', () async {
      var runs = 0;
      final s = HomeWidgetSyncScheduler(
        sync: () async {
          runs++;
          if (runs == 1) throw StateError('platform channel down');
        },
        debounce: _debounce,
      );
      addTearDown(s.dispose);

      s.poke();
      await Future<void>.delayed(_settle);
      s.poke();
      await Future<void>.delayed(_settle);
      expect(runs, 2);
    });
  });

  group('widgetChangeSignals', () {
    late AppDatabase db;
    late int categoryId;
    late int syncs;
    late HomeWidgetSyncScheduler scheduler;

    setUp(() async {
      db = openTestDatabase(seed: true);
      categoryId = (await db.categoryRepository.getAll()).first.id;
      syncs = 0;
      scheduler = HomeWidgetSyncScheduler(
        sync: () async => syncs++,
        changes: widgetChangeSignals(db),
        debounce: _debounce,
      );
      // Let drift register the stream listener before the first write.
      await Future<void>.delayed(_settle);
    });

    tearDown(() async {
      scheduler.dispose();
      await db.close();
    });

    test('a transaction written into last month triggers a sync', () async {
      final now = DateTime.now();
      await db.transactionRepository.create(
        TransactionsCompanion.insert(
          amountPaise: 12000,
          type: TransactionType.expense,
          categoryId: categoryId,
          occurredAt: DateTime(now.year, now.month - 1, 10, 12),
        ),
      );

      await Future<void>.delayed(_settle);
      expect(syncs, 1);
    });

    test('a budget write triggers a sync', () async {
      final now = DateTime.now();
      await db.budgetRepository.create(
        BudgetsCompanion.insert(
          amountPaise: 500000,
          periodStart: DateTime(now.year, now.month),
        ),
      );

      await Future<void>.delayed(_settle);
      expect(syncs, 1);
    });

    test('a category rename triggers a sync', () async {
      await db.categoryRepository.updateCategory(
        categoryId,
        const CategoriesCompanion(name: Value('Renamed')),
      );

      await Future<void>.delayed(_settle);
      expect(syncs, 1);
    });

    test('a settings-only write does not trigger a sync', () async {
      await db.settingsRepository.updateSettings(
        const SettingsCompanion(themeMode: Value('light')),
      );

      await Future<void>.delayed(_settle);
      expect(syncs, 0);
    });

    test('a burst of writes (an import) runs one sync', () async {
      final now = DateTime.now();
      for (var i = 0; i < 6; i++) {
        await db.transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: 100 + i,
            type: TransactionType.expense,
            categoryId: categoryId,
            occurredAt: DateTime(now.year, now.month, 1, 9, i),
          ),
        );
      }

      await Future<void>.delayed(_settle);
      expect(syncs, 1);
    });
  });
}
