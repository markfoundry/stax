import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';

import 'test_utils.dart';

void main() {
  late AppDatabase db;

  tearDown(() => db.close());

  AccountsCompanion cash() =>
      AccountsCompanion.insert(name: 'Cash', type: 'cash', color: '#66BB6A');

  test('create + getById round-trips an account', () async {
    db = openTestDatabase();
    final id = await db.accountRepository.create(cash());

    final account = await db.accountRepository.getById(id);

    expect(account, isNotNull);
    expect(account!.name, 'Cash');
    expect(account.type, 'cash');
    expect(account.archived, isFalse);
  });

  test('getAll orders accounts by name', () async {
    db = openTestDatabase();
    await db.accountRepository.create(
      AccountsCompanion.insert(name: 'UPI', type: 'upi', color: '#42A5F5'),
    );
    await db.accountRepository.create(cash());

    final all = await db.accountRepository.getAll();

    expect(all.map((a) => a.name), ['Cash', 'UPI']);
  });

  test('updateAccount can archive an account', () async {
    db = openTestDatabase();
    final id = await db.accountRepository.create(cash());

    await db.accountRepository.updateAccount(
      id,
      const AccountsCompanion(archived: Value(true)),
    );

    final updated = await db.accountRepository.getById(id);
    expect(updated!.archived, isTrue);
  });

  test('deleteAccount removes the row', () async {
    db = openTestDatabase();
    final id = await db.accountRepository.create(cash());

    await db.accountRepository.deleteAccount(id);

    expect(await db.accountRepository.getById(id), isNull);
  });

  test('seeding on first run inserts the 4 default accounts', () async {
    db = openTestDatabase(seed: true);

    final all = await db.accountRepository.getAll();

    expect(
      all.map((a) => a.name),
      containsAll(['Cash', 'UPI', 'Card', 'Bank']),
    );
    expect(all, hasLength(4));
  });
}
