// Case-insensitive, whitespace-trimmed uniqueness for category, tag and
// account names. The plain create/update stay unchecked (seeding, CSV import
// and restore must cope with whatever is stored), and a legacy duplicate that
// is already in a real database must never trap its rows.

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/unique_name.dart';
import 'package:stax/data/local/enums.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  CategoriesCompanion category(String name) => CategoriesCompanion.insert(
    name: name,
    color: '#42A5F5',
    icon: 'category',
    kind: CategoryKind.expense,
  );

  group('categories', () {
    test(
      'create refuses a case or whitespace variant of an existing name',
      () async {
        await db.categoryRepository.createUnique(category('Food'));

        for (final clash in ['food', 'FOOD', '  Food  ', 'fOoD']) {
          await expectLater(
            db.categoryRepository.createUnique(category(clash)),
            throwsA(isA<DuplicateNameException>()),
            reason: '"$clash" should collide with "Food"',
          );
        }
        expect(await db.categoryRepository.getAll(), hasLength(1));
      },
    );

    test('the message names the clashing name for the user', () async {
      await db.categoryRepository.createUnique(category('Food'));

      await expectLater(
        db.categoryRepository.createUnique(category(' food ')),
        throwsA(
          isA<DuplicateNameException>().having(
            (e) => e.message,
            'message',
            'A category named "food" already exists',
          ),
        ),
      );
    });

    test('a different name is created', () async {
      await db.categoryRepository.createUnique(category('Food'));
      await db.categoryRepository.createUnique(category('Fuel'));

      expect(await db.categoryRepository.getAll(), hasLength(2));
    });

    test('rename refuses another category name but allows its own', () async {
      final foodId = await db.categoryRepository.createUnique(category('Food'));
      final fuelId = await db.categoryRepository.createUnique(category('Fuel'));

      await expectLater(
        db.categoryRepository.updateCategoryUnique(
          fuelId,
          const CategoriesCompanion(name: Value('food')),
        ),
        throwsA(isA<DuplicateNameException>()),
      );
      expect((await db.categoryRepository.getById(fuelId))!.name, 'Fuel');

      // Re-casing its own name is not a clash.
      await db.categoryRepository.updateCategoryUnique(
        foodId,
        const CategoriesCompanion(name: Value('FOOD')),
      );
      expect((await db.categoryRepository.getById(foodId))!.name, 'FOOD');
    });

    test(
      'an existing duplicate pair is still editable and deletable',
      () async {
        // Legacy rows made before uniqueness existed, via the unchecked create.
        final a = await db.categoryRepository.create(category('Food'));
        final b = await db.categoryRepository.create(category('food'));

        // Same name, new colour: not a rename, so no check and no throw.
        await db.categoryRepository.updateCategoryUnique(
          b,
          const CategoriesCompanion(
            name: Value('food'),
            color: Value('#000000'),
          ),
        );
        expect((await db.categoryRepository.getById(b))!.color, '#000000');

        // Moving off the clash is allowed; moving onto one is not.
        await db.categoryRepository.updateCategoryUnique(
          b,
          const CategoriesCompanion(name: Value('Groceries')),
        );
        await expectLater(
          db.categoryRepository.updateCategoryUnique(
            b,
            const CategoriesCompanion(name: Value('food')),
          ),
          throwsA(isA<DuplicateNameException>()),
        );
        expect(await db.categoryRepository.getById(a), isNotNull);
      },
    );
  });

  group('tags', () {
    TagsCompanion tag(String name) =>
        TagsCompanion.insert(name: name, color: '#42A5F5');

    test('create and rename refuse a case variant', () async {
      await db.tagRepository.createUnique(tag('Work'));
      final other = await db.tagRepository.createUnique(tag('Travel'));

      await expectLater(
        db.tagRepository.createUnique(tag(' work')),
        throwsA(isA<DuplicateNameException>()),
      );
      await expectLater(
        db.tagRepository.updateTagUnique(
          other,
          const TagsCompanion(name: Value('WORK')),
        ),
        throwsA(isA<DuplicateNameException>()),
      );
      expect(await db.tagRepository.getAll(), hasLength(2));
    });

    test('a legacy duplicate keeps working', () async {
      await db.tagRepository.create(tag('Work'));
      final dup = await db.tagRepository.create(tag('work'));

      await db.tagRepository.updateTagUnique(
        dup,
        const TagsCompanion(name: Value('work'), color: Value('#000000')),
      );
      expect((await db.tagRepository.getById(dup))!.color, '#000000');
      expect(await db.tagRepository.getAll(), hasLength(2));
    });
  });

  group('accounts', () {
    AccountsCompanion account(String name) =>
        AccountsCompanion.insert(name: name, type: 'bank', color: '#26A69A');

    test('create and rename refuse a case variant', () async {
      await db.accountRepository.createUnique(account('HDFC'));
      final other = await db.accountRepository.createUnique(account('SBI'));

      await expectLater(
        db.accountRepository.createUnique(account('hdfc ')),
        throwsA(isA<DuplicateNameException>()),
      );
      await expectLater(
        db.accountRepository.updateAccountUnique(
          other,
          const AccountsCompanion(name: Value('Hdfc')),
        ),
        throwsA(isA<DuplicateNameException>()),
      );
      expect(await db.accountRepository.getAll(), hasLength(2));
    });

    test('a legacy duplicate keeps working', () async {
      await db.accountRepository.create(account('HDFC'));
      final dup = await db.accountRepository.create(account('hdfc'));

      await db.accountRepository.updateAccountUnique(
        dup,
        const AccountsCompanion(name: Value('hdfc'), color: Value('#000000')),
      );
      expect((await db.accountRepository.getById(dup))!.color, '#000000');
    });
  });
}
