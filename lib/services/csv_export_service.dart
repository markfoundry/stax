import 'dart:convert';

import 'package:share_plus/share_plus.dart';

import '../data/local/daos/account_repository.dart';
import '../data/local/daos/category_repository.dart';
import '../data/local/daos/transaction_repository.dart';
import 'csv_transaction_codec.dart';

/// Builds and shares a CSV of every transaction. Backs Settings > Data >
/// "Export CSV".
class CsvExportService {
  const CsvExportService();

  /// Joins every transaction with its category/account name and encodes the
  /// result as CSV - pure data assembly with no file IO, so it's directly
  /// testable against an in-memory database.
  Future<String> buildCsv({
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
  }) async {
    final transactions = await transactionRepository.getAll();
    final categoryNames = {
      for (final c in await categoryRepository.getAll()) c.id: c.name,
    };
    final accountNames = {
      for (final a in await accountRepository.getAll()) a.id: a.name,
    };

    final rows = transactions
        .map(
          (t) => CsvTransactionRow(
            occurredAt: t.occurredAt,
            type: t.type,
            amountPaise: t.amountPaise,
            categoryName: categoryNames[t.categoryId] ?? 'Other',
            accountName: t.accountId == null ? null : accountNames[t.accountId],
            payee: t.payee,
            note: t.note,
            source: t.source,
          ),
        )
        .toList();

    return encodeTransactionsCsv(rows);
  }

  /// Shares [buildCsv]'s output via the native share sheet (or the Web
  /// Share API/download on web). Builds the [XFile] straight from bytes
  /// rather than writing a temp file first - see BackupService.shareBackup
  /// for why. Platform-channel call - not unit-tested, exercised manually.
  Future<void> shareCsv({
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
  }) async {
    final csvContent = await buildCsv(
      transactionRepository: transactionRepository,
      categoryRepository: categoryRepository,
      accountRepository: accountRepository,
    );

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(csvContent),
            name: 'stax_transactions.csv',
            mimeType: 'text/csv',
          ),
        ],
        subject: 'Stax transactions',
      ),
    );
  }
}
