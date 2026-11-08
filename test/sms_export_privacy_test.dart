import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/backup_service.dart';
import 'package:stax/services/csv_export_service.dart';
import 'package:stax/services/csv_import_service.dart';
import 'package:stax/services/csv_transaction_codec.dart';

import 'test_utils.dart';

const _marker = 'RAWSMSMARKER7f3a';

void main() {
  late AppDatabase db;
  late int foodId;

  setUp(() async {
    db = openTestDatabase(seed: true);
    final categories = await db.categoryRepository.getAll();
    foodId = categories.firstWhere((c) => c.name == 'Food & Dining').id;
    final txId = await db.transactionRepository.create(
      TransactionsCompanion.insert(
        amountPaise: 25000,
        type: TransactionType.expense,
        categoryId: foodId,
        payee: const Value('swiggy.store@axisbank'),
        occurredAt: DateTime(2026, 11, 8, 10, 30),
        source: const Value(TransactionSource.sms),
      ),
    );
    for (final (fingerprint, status, tx) in [
      ('fp-pending', CaptureStatus.pending, null),
      ('fp-confirmed', CaptureStatus.confirmed, txId),
    ]) {
      await db
          .into(db.pendingCaptures)
          .insert(
            PendingCapturesCompanion.insert(
              fingerprint: fingerprint,
              status: status,
              rawText: const Value('Rs 250 debited. Ref $_marker'),
              sender: 'AX-HDFCBK',
              amountPaise: 25000,
              type: TransactionType.expense,
              merchantKey: const Value('swiggy.store@axisbank'),
              occurredAt: DateTime(2026, 11, 8, 10, 30),
              transactionId: Value(tx),
            ),
          );
    }
    await db.settingsRepository.updateSettings(
      const SettingsCompanion(smsCaptureEnabled: Value(true)),
    );
  });
  tearDown(() => db.close());

  Future<String> backupJson() => const BackupService().buildBackupJson(
    transactionRepository: db.transactionRepository,
    categoryRepository: db.categoryRepository,
    accountRepository: db.accountRepository,
    budgetRepository: db.budgetRepository,
    recurringRuleRepository: db.recurringRuleRepository,
  );

  Future<String> csv() => const CsvExportService().buildCsv(
    transactionRepository: db.transactionRepository,
    categoryRepository: db.categoryRepository,
    accountRepository: db.accountRepository,
  );

  Future<CsvImportSummary> importInto(AppDatabase target, String content) =>
      const CsvImportService().importCsv(
        csvContent: content,
        transactionRepository: target.transactionRepository,
        categoryRepository: target.categoryRepository,
        accountRepository: target.accountRepository,
        database: target,
      );

  test('backup JSON never carries SMS raw text or capture settings', () async {
    final json = await backupJson();
    expect(json, isNot(contains(_marker)));
    expect(json, isNot(contains('rawText')));
    expect(json, isNot(contains('smsCaptureEnabled')));
    expect(json, contains('"source": "sms"'));
  });

  test('CSV export never carries SMS raw text', () async {
    expect(await csv(), isNot(contains(_marker)));
  });

  test('source sms round-trips through CSV export and import', () async {
    final content = await csv();
    expect(
      parseTransactionsCsv(content).rows.single.row.source,
      TransactionSource.sms,
    );

    final target = openTestDatabase(seed: true);
    addTearDown(target.close);
    final summary = await importInto(target, content);

    expect(summary.importedCount, 1);
    final restored = (await target.transactionRepository.getAll()).single;
    expect(restored.source, TransactionSource.sms);
    final settings = await target.settingsRepository.getSettings();
    expect(settings.smsCaptureEnabled, isFalse);
  });

  test('a v1.1.0 CSV without the origin column still restores', () async {
    final target = openTestDatabase(seed: true);
    addTearDown(target.close);
    const v110 =
        'date,type,amount,category,account,payee,note\n'
        '2026-07-01T09:00:00.000,expense,120.50,Food & Dining,Cash,Cafe,\n'
        '2026-07-02T09:00:00.000,income,5000.00,Income,Bank,,salary\n';

    final summary = await importInto(target, v110);

    expect(summary.importedCount, 2);
    final restored = await target.transactionRepository.getAll();
    expect(
      restored.map((t) => t.source),
      everyElement(TransactionSource.manual),
    );
    final settings = await target.settingsRepository.getSettings();
    expect(settings.smsCaptureEnabled, isFalse);
  });
}
