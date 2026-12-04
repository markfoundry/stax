import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/ui/screens/transactions/transaction_filters.dart';

void main() {
  Transaction tx({
    int id = 1,
    int amountPaise = 1000,
    TransactionType type = TransactionType.expense,
    int categoryId = 1,
    int? accountId,
    DateTime? occurredAt,
  }) => Transaction(
    id: id,
    amountPaise: amountPaise,
    type: type,
    categoryId: categoryId,
    accountId: accountId,
    occurredAt: occurredAt ?? DateTime(2026, 7, 10, 12),
    createdAt: DateTime(2026, 7, 10, 12),
    updatedAt: DateTime(2026, 7, 10, 12),
    source: TransactionSource.manual,
    excludeFromBudget: false,
  );

  group('isActive / activeGroupCount', () {
    test('empty filters are inactive', () {
      expect(TransactionFilters.empty.isActive, isFalse);
      expect(TransactionFilters.empty.activeGroupCount, 0);
    });

    test(
      'each field counts as exactly one active group regardless of size',
      () {
        final filters = TransactionFilters(categoryIds: {1, 2, 3});
        expect(filters.isActive, isTrue);
        expect(filters.activeGroupCount, 1);
      },
    );

    test('amount min and max together still count as one group', () {
      const filters = TransactionFilters(
        minAmountPaise: 100,
        maxAmountPaise: 500,
      );
      expect(filters.activeGroupCount, 1);
    });

    test('multiple distinct groups each add to the count', () {
      final filters = TransactionFilters(
        categoryIds: const {1},
        accountIds: const {2},
        type: TransactionType.income,
      );
      expect(filters.activeGroupCount, 3);
    });
  });

  group('matches - type', () {
    test('no type constraint matches both expense and income', () {
      expect(
        TransactionFilters.empty.matches(tx(type: TransactionType.expense), {}),
        isTrue,
      );
      expect(
        TransactionFilters.empty.matches(tx(type: TransactionType.income), {}),
        isTrue,
      );
    });

    test('excludes a transaction of the other type', () {
      const filters = TransactionFilters(type: TransactionType.income);
      expect(filters.matches(tx(type: TransactionType.expense), {}), isFalse);
      expect(filters.matches(tx(type: TransactionType.income), {}), isTrue);
    });
  });

  group('matches - category', () {
    test('empty categoryIds imposes no constraint', () {
      expect(TransactionFilters.empty.matches(tx(categoryId: 42), {}), isTrue);
    });

    test('matches any id in the set', () {
      final filters = TransactionFilters(categoryIds: const {1, 2});
      expect(filters.matches(tx(categoryId: 1), {}), isTrue);
      expect(filters.matches(tx(categoryId: 2), {}), isTrue);
      expect(filters.matches(tx(categoryId: 3), {}), isFalse);
    });
  });

  group('matches - account', () {
    test(
      'a transaction with no account never matches an active account filter',
      () {
        final filters = TransactionFilters(accountIds: const {1});
        expect(filters.matches(tx(accountId: null), {}), isFalse);
      },
    );

    test('matches the right account id', () {
      final filters = TransactionFilters(accountIds: const {5});
      expect(filters.matches(tx(accountId: 5), {}), isTrue);
      expect(filters.matches(tx(accountId: 6), {}), isFalse);
    });
  });

  group('matches - amount range', () {
    test('min only excludes anything below it', () {
      const filters = TransactionFilters(minAmountPaise: 500);
      expect(filters.matches(tx(amountPaise: 499), {}), isFalse);
      expect(filters.matches(tx(amountPaise: 500), {}), isTrue);
      expect(filters.matches(tx(amountPaise: 5000), {}), isTrue);
    });

    test('max only excludes anything above it', () {
      const filters = TransactionFilters(maxAmountPaise: 500);
      expect(filters.matches(tx(amountPaise: 501), {}), isFalse);
      expect(filters.matches(tx(amountPaise: 500), {}), isTrue);
    });

    test('min and max together bound both ends', () {
      const filters = TransactionFilters(
        minAmountPaise: 100,
        maxAmountPaise: 500,
      );
      expect(filters.matches(tx(amountPaise: 50), {}), isFalse);
      expect(filters.matches(tx(amountPaise: 300), {}), isTrue);
      expect(filters.matches(tx(amountPaise: 900), {}), isFalse);
    });
  });

  group('matches - date range', () {
    test('is inclusive of both the start and end day, whole day', () {
      final filters = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 7, 5),
          end: DateTime(2026, 7, 10),
        ),
      );
      // Right at the start of the first day.
      expect(
        filters.matches(tx(occurredAt: DateTime(2026, 7, 5, 0, 0)), {}),
        isTrue,
      );
      // Late in the last day - still inside it despite a nonzero time.
      expect(
        filters.matches(tx(occurredAt: DateTime(2026, 7, 10, 23, 59)), {}),
        isTrue,
      );
      // Just outside either edge.
      expect(
        filters.matches(tx(occurredAt: DateTime(2026, 7, 4, 23, 59)), {}),
        isFalse,
      );
      expect(
        filters.matches(tx(occurredAt: DateTime(2026, 7, 11, 0, 0)), {}),
        isFalse,
      );
    });
  });

  group('matches - tags', () {
    final work = Tag(id: 1, name: 'Work', color: '#42A5F5');
    final travel = Tag(id: 2, name: 'Travel', color: '#AB47BC');

    test('empty tagIds imposes no constraint', () {
      expect(TransactionFilters.empty.matches(tx(id: 9), {}), isTrue);
    });

    test('matches when the transaction has at least one selected tag', () {
      final filters = TransactionFilters(tagIds: {work.id});
      final tagsByTransaction = {
        9: [work, travel],
      };
      expect(filters.matches(tx(id: 9), tagsByTransaction), isTrue);
    });

    test('excludes a transaction whose tags do not intersect the filter', () {
      final filters = TransactionFilters(tagIds: {work.id});
      final tagsByTransaction = {
        9: [travel],
      };
      expect(filters.matches(tx(id: 9), tagsByTransaction), isFalse);
    });

    test('excludes a transaction absent from the map (no tags at all)', () {
      final filters = TransactionFilters(tagIds: {work.id});
      expect(filters.matches(tx(id: 9), {}), isFalse);
    });
  });

  group('withType / withoutX helpers', () {
    test('withType only changes type, preserving every other field', () {
      final base = TransactionFilters(
        categoryIds: const {1},
        minAmountPaise: 100,
      );
      final updated = base.withType(TransactionType.income);

      expect(updated.type, TransactionType.income);
      expect(updated.categoryIds, {1});
      expect(updated.minAmountPaise, 100);
    });

    test('withoutCategories clears only categoryIds', () {
      final base = TransactionFilters(
        categoryIds: const {1},
        accountIds: const {2},
      );
      final updated = base.withoutCategories();

      expect(updated.categoryIds, isEmpty);
      expect(updated.accountIds, {2});
    });

    test('withoutAccounts clears only accountIds', () {
      final base = TransactionFilters(
        categoryIds: const {1},
        accountIds: const {2},
      );
      expect(base.withoutAccounts().accountIds, isEmpty);
      expect(base.withoutAccounts().categoryIds, {1});
    });

    test('withoutTags clears only tagIds', () {
      final base = TransactionFilters(
        tagIds: const {1},
        categoryIds: const {2},
      );
      expect(base.withoutTags().tagIds, isEmpty);
      expect(base.withoutTags().categoryIds, {2});
    });

    test('withoutDateRange clears only dateRange', () {
      final base = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 7, 1),
          end: DateTime(2026, 7, 2),
        ),
        categoryIds: const {1},
      );
      expect(base.withoutDateRange().dateRange, isNull);
      expect(base.withoutDateRange().categoryIds, {1});
    });

    test('withoutAmountRange clears both min and max', () {
      const base = TransactionFilters(minAmountPaise: 100, maxAmountPaise: 500);
      final updated = base.withoutAmountRange();
      expect(updated.minAmountPaise, isNull);
      expect(updated.maxAmountPaise, isNull);
    });
  });

  group('summaryScopeLabel', () {
    final now = DateTime(2026, 11, 28);
    String label(
      TransactionFilters f, {
      bool typeChip = false,
      bool searching = false,
      String? monthLabel,
    }) => summaryScopeLabel(
      f,
      typeChip: typeChip,
      searching: searching,
      monthLabel: monthLabel,
      now: now,
    );

    test('says "All time" when nothing narrows the list', () {
      expect(label(TransactionFilters.empty), 'All time');
    });

    test('names the month being shown, with the filters on top of it', () {
      expect(
        label(TransactionFilters.empty, monthLabel: 'November'),
        'November',
      );
      expect(
        label(
          const TransactionFilters(type: TransactionType.income),
          searching: true,
          monthLabel: 'November',
        ),
        'November · 2 filters',
      );
    });

    test('a date range replaces the month', () {
      final f = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 11, 28),
        ),
      );
      expect(label(f, monthLabel: 'November'), 'Nov 1 - 28');
    });

    test('names a date range, short inside one month', () {
      final f = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 11, 28),
        ),
      );
      expect(label(f), 'Nov 1 - 28');
    });

    test('a one-day range is just that day', () {
      final f = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 11, 5),
          end: DateTime(2026, 11, 5),
        ),
      );
      expect(label(f), 'Nov 5');
    });

    test('a range across months names both', () {
      final f = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2026, 10, 28),
          end: DateTime(2026, 11, 3),
        ),
      );
      expect(label(f), 'Oct 28 - Nov 3');
    });

    test('adds the year when the range is not in this year', () {
      final past = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2025, 11, 1),
          end: DateTime(2025, 11, 28),
        ),
      );
      expect(label(past), 'Nov 1 - 28, 2025');

      final across = TransactionFilters(
        dateRange: DateTimeRange(
          start: DateTime(2025, 12, 28),
          end: DateTime(2026, 1, 3),
        ),
      );
      expect(label(across), 'Dec 28, 2025 - Jan 3, 2026');
    });

    test('counts filter groups, not values', () {
      const f = TransactionFilters(
        categoryIds: {1, 2, 3},
        accountIds: {4},
        minAmountPaise: 100,
      );
      expect(label(f), '3 filters');
      expect(label(const TransactionFilters(tagIds: {1})), '1 filter');
    });

    test('a date range plus other filters reads as both', () {
      final f = TransactionFilters(
        categoryIds: const {1},
        tagIds: const {2},
        dateRange: DateTimeRange(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 11, 28),
        ),
      );
      expect(label(f), 'Nov 1 - 28 · 2 filters');
    });

    test('the type chip and a search each count as a filter', () {
      expect(label(TransactionFilters.empty, typeChip: true), '1 filter');
      expect(label(TransactionFilters.empty, searching: true), '1 filter');
      expect(
        label(
          const TransactionFilters(categoryIds: {1}),
          typeChip: true,
          searching: true,
        ),
        '3 filters',
      );
    });

    test('the chip does not double count the sheet\'s own type filter', () {
      const f = TransactionFilters(type: TransactionType.expense);
      expect(label(f, typeChip: true), '1 filter');
    });
  });
}
