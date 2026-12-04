import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stax/services/backup/backup_format.dart';

void main() {
  group('rejects', () {
    Map<String, dynamic> good() =>
        jsonDecode(utf8.decode(utf8.encode(_goodJson))) as Map<String, dynamic>;

    Uint8List enc(Object? o) => Uint8List.fromList(utf8.encode(jsonEncode(o)));

    void rejects(String why, Uint8List bytes, [String? messagePart]) {
      test(why, () {
        expect(
          () => BackupData.parse(bytes),
          throwsA(
            isA<BackupFormatException>().having(
              (e) => e.message,
              'message',
              messagePart == null ? isNotEmpty : contains(messagePart),
            ),
          ),
        );
      });
    }

    test('the baseline file parses', () {
      expect(BackupData.parse(enc(good())).transactions, hasLength(1));
    });

    rejects('empty file', Uint8List(0), 'empty');
    rejects(
      'not json',
      Uint8List.fromList(utf8.encode('date,amount\n1,2')),
      'not a Stax backup',
    );
    rejects(
      'not utf8',
      Uint8List.fromList([0xff, 0xfe, 0x00, 0x9f]),
      'not a Stax backup',
    );
    rejects('a json list', enc([1, 2, 3]), 'not a Stax backup');
    rejects('some other json', enc({'hello': 'world'}), 'not a Stax backup');
    rejects('too big', Uint8List(backupMaxBytes + 1), '50 MB');
    rejects(
      'wrong format name',
      enc(good()..['format'] = 'other'),
      'not a Stax backup',
    );
    rejects('a newer version', enc(good()..['version'] = 3), 'newer version');
    rejects('version 0', enc(good()..['version'] = 0), 'valid version');
    rejects('version as text', enc(good()..['version'] = '2'), 'valid version');
    rejects('v2 labelled as 1', enc(good()..['version'] = 1), 'valid version');
    rejects('no data section', enc(good()..remove('data')), 'data section');

    Uint8List edit(void Function(Map<String, dynamic> data) change) {
      final f = good();
      change(f['data'] as Map<String, dynamic>);
      return enc(f);
    }

    Map<String, dynamic> row(Map<String, dynamic> d, String table) =>
        (d[table] as List).first as Map<String, dynamic>;

    rejects('missing section', edit((d) => d.remove('tags')), '"tags"');
    rejects('section is not a list', edit((d) => d['budgets'] = 5), 'budgets');
    rejects(
      'entry is not an object',
      edit((d) => d['budgets'] = [1]),
      'budgets #1',
    );
    rejects(
      'amount as text',
      edit((d) => row(d, 'transactions')['amountPaise'] = '100'),
      'amountPaise',
    );
    rejects(
      'amount as decimal',
      edit((d) => row(d, 'transactions')['amountPaise'] = 10.5),
      'amountPaise',
    );
    rejects(
      'amount missing',
      edit((d) => row(d, 'transactions').remove('amountPaise')),
      'amountPaise',
    );
    rejects(
      'unknown type',
      edit((d) => row(d, 'transactions')['type'] = 'refund'),
      '"type"',
    );
    rejects(
      'bad date',
      edit((d) => row(d, 'transactions')['occurredAt'] = 'yesterday'),
      'occurredAt',
    );
    rejects(
      'date as number',
      edit((d) => row(d, 'transactions')['occurredAt'] = 1700000000),
      'occurredAt',
    );
    rejects(
      'bad colour',
      edit((d) => row(d, 'categories')['color'] = 'red'),
      'colour',
    );
    rejects(
      'empty name',
      edit((d) => row(d, 'categories')['name'] = ''),
      'name',
    );
    rejects(
      'name too long',
      edit((d) => row(d, 'tags')['name'] = 'x' * 65),
      'name',
    );
    rejects(
      'id zero',
      edit((d) => row(d, 'transactions')['id'] = 0),
      'out of range',
    );
    rejects(
      'id huge',
      edit((d) => row(d, 'transactions')['id'] = 9223372036854775807),
      'out of range',
    );
    rejects(
      'bool as text',
      edit((d) => row(d, 'categories')['archived'] = 'no'),
      'archived',
    );
    rejects(
      'interval zero',
      edit((d) => row(d, 'recurringRules')['interval'] = 0),
      'interval',
    );
    rejects(
      'bad theme',
      edit((d) => (d['settings'] as Map)['themeMode'] = 'neon'),
      'themeMode',
    );
    rejects(
      'settings not an object',
      edit((d) => d['settings'] = []),
      'settings',
    );

    rejects(
      'duplicate ids',
      edit(
        (d) => (d['transactions'] as List).add(Map.of(row(d, 'transactions'))),
      ),
      'more than once',
    );
    rejects(
      'transaction points to a missing category',
      edit((d) => row(d, 'transactions')['categoryId'] = 99),
      'category',
    );
    rejects(
      'transaction points to a missing account',
      edit((d) => row(d, 'transactions')['accountId'] = 99),
      'account',
    );
    rejects(
      'transaction points to a missing rule',
      edit((d) => row(d, 'transactions')['recurringRuleId'] = 99),
      'recurring rule',
    );
    rejects(
      'rule points to a missing category',
      edit((d) => row(d, 'recurringRules')['categoryId'] = 99),
      'category',
    );
    rejects(
      'budget points to a missing category',
      edit((d) => row(d, 'budgets')['categoryId'] = 99),
      'category',
    );
    rejects(
      'tag link points to a missing tag',
      edit((d) => row(d, 'transactionTags')['tagId'] = 99),
      'tag',
    );
    rejects(
      'tag link points to a missing transaction',
      edit((d) => row(d, 'transactionTags')['transactionId'] = 99),
      'transaction',
    );
    rejects(
      'merchant rule points to a missing category',
      edit((d) => row(d, 'merchantRules')['categoryId'] = 99),
      'category',
    );
    rejects(
      'linked account is missing',
      edit((d) => row(d, 'captureAccountLinks')['accountId'] = 99),
      'account',
    );
    rejects(
      'two budgets for one category and month',
      edit((d) {
        final b = Map.of(row(d, 'budgets'))..['id'] = 2;
        (d['budgets'] as List).add(b);
      }),
      'same category and month',
    );
    rejects(
      'the same tag twice on one transaction',
      edit(
        (d) => (d['transactionTags'] as List).add(
          Map.of(row(d, 'transactionTags')),
        ),
      ),
      'same tag twice',
    );
    rejects(
      'no categories',
      edit((d) {
        d['categories'] = [];
        d['transactions'] = [];
        d['budgets'] = [];
        d['recurringRules'] = [];
        d['merchantRules'] = [];
        d['transactionTags'] = [];
      }),
      'no categories',
    );
    rejects(
      'nothing to restore',
      edit((d) {
        d['transactions'] = [];
        d['budgets'] = [];
        d['recurringRules'] = [];
        d['savingsGoals'] = [];
        d['transactionTags'] = [];
      }),
      'nothing to restore',
    );

    test('a file from before the pad setting restores with the pad on', () {
      final settings = BackupData.parse(enc(good())).settings!;
      expect(settings.calculatorPad, isTrue);
    });

    test('the pad setting round trips', () {
      final data = good();
      ((data['data'] as Map)['settings'] as Map)['calculatorPad'] = false;
      expect(BackupData.parse(enc(data)).settings!.calculatorPad, isFalse);
    });

    test('a v1 file missing a core section is rejected', () {
      final v1 =
          jsonDecode(utf8.decode(utf8.encode(_goodV1))) as Map<String, dynamic>
            ..remove('accounts');
      expect(
        () => BackupData.parse(enc(v1)),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('excludeFromBudget', () {
    Map<String, dynamic> file() =>
        jsonDecode(_goodJson) as Map<String, dynamic>;
    Map<String, dynamic> firstTransaction(Map<String, dynamic> f) =>
        ((f['data'] as Map<String, dynamic>)['transactions'] as List).first
            as Map<String, dynamic>;
    Uint8List enc(Object? o) => Uint8List.fromList(utf8.encode(jsonEncode(o)));

    test('a backup from before the switch restores as counted', () {
      final tx = BackupData.parse(enc(file())).transactions.single;

      expect(tx.excludeFromBudget, isFalse);
    });

    test('the flag survives a read, a write and a read again', () {
      final f = file();
      firstTransaction(f)['excludeFromBudget'] = true;

      final once = BackupData.parse(enc(f));
      expect(once.transactions.single.excludeFromBudget, isTrue);

      final written = once.toJson(
        appVersion: '1.3.2',
        schemaVersion: 7,
        exportedAt: DateTime.utc(2026, 12, 4),
      );
      expect(firstTransaction(written.cast())['excludeFromBudget'], isTrue);

      final twice = BackupData.parse(enc(written));
      expect(twice.transactions.single.excludeFromBudget, isTrue);
    });
  });
}

const _goodJson = '''
{
  "format": "stax-backup",
  "version": 2,
  "appVersion": "1.2.0",
  "schemaVersion": 5,
  "exportedAt": "2026-11-28T10:00:00.000Z",
  "data": {
    "categories": [
      {"id": 1, "name": "Food", "color": "#FF7043", "icon": "restaurant", "kind": "expense", "sortOrder": 0, "archived": false}
    ],
    "accounts": [
      {"id": 1, "name": "Cash", "type": "cash", "color": "#66BB6A", "archived": false}
    ],
    "transactions": [
      {"id": 1, "amountPaise": 12050, "type": "expense", "categoryId": 1, "accountId": 1, "payee": "Cafe", "note": null,
       "occurredAt": "2026-07-01T03:30:00.000Z", "createdAt": "2026-07-01T03:30:05.000Z", "updatedAt": "2026-07-01T03:30:05.000Z",
       "source": "manual", "receiptPath": null, "recurringRuleId": null}
    ],
    "tags": [{"id": 1, "name": "Work", "color": "#42A5F5"}],
    "transactionTags": [{"transactionId": 1, "tagId": 1}],
    "budgets": [
      {"id": 1, "categoryId": 1, "amountPaise": 100000, "periodType": "monthly", "periodStart": "2026-06-30T18:30:00.000Z", "createdAt": "2026-07-01T03:30:00.000Z"}
    ],
    "recurringRules": [
      {"id": 1, "amountPaise": 49900, "type": "expense", "categoryId": 1, "accountId": null, "payee": "Netflix", "note": null,
       "frequency": "monthly", "interval": 1, "nextRunAt": "2026-08-17T04:30:00.000Z", "anchorDay": 17, "endAt": null, "active": true}
    ],
    "savingsGoals": [
      {"id": 1, "name": "Laptop", "targetPaise": 9000000, "savedPaise": 0, "deadline": null, "color": "#66BB6A", "icon": "laptop", "createdAt": "2026-07-01T03:30:00.000Z"}
    ],
    "settings": {"displayName": "A", "currencyCode": "INR", "monthStartDay": 1, "themeMode": "dark",
      "budgetAlertsEnabled": true, "billRemindersEnabled": true, "billReminderLeadDays": 1},
    "merchantRules": [
      {"merchantKey": "swiggy", "kind": "category", "categoryId": 1, "autoAdd": false, "trustedSender": null, "maxConfirmedPaise": 0, "updatedAt": "2026-07-01T03:30:00.000Z"}
    ],
    "captureAccountLinks": [{"last4": "1234", "accountId": 1}]
  }
}
''';

const _goodV1 = '''
{
  "app": "stax", "version": 1, "exportedAt": "2026-07-10T12:00:00.000",
  "categories": [{"id": 1, "name": "Food", "color": "#FF7043", "icon": "restaurant", "kind": "expense", "sortOrder": 0, "archived": false}],
  "accounts": [{"id": 1, "name": "Cash", "type": "cash", "color": "#66BB6A", "archived": false}],
  "transactions": [{"id": 1, "amountPaise": 100, "type": "expense", "categoryId": 1, "accountId": null, "payee": null, "note": null,
    "occurredAt": "2026-07-01T09:00:00.000", "createdAt": "2026-07-01T09:00:00.000", "updatedAt": "2026-07-01T09:00:00.000", "source": "manual"}],
  "budgets": [],
  "recurringRules": []
}
''';
