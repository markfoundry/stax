import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';

import '../data/local/app_database.dart';
import '../data/local/daos/account_repository.dart';
import '../data/local/daos/category_repository.dart';
import '../data/local/daos/transaction_repository.dart';
import '../data/local/enums.dart';
import 'csv_transaction_codec.dart';

export 'csv_transaction_codec.dart' show CsvRowIssue;

/// Result of one import: how many transactions landed, how many categories
/// had to be auto-created, and every row that was skipped (with why).
class CsvImportSummary {
  final int importedCount;
  final int categoriesCreated;
  final List<CsvRowIssue> skipped;

  const CsvImportSummary({
    required this.importedCount,
    required this.categoriesCreated,
    required this.skipped,
  });
}

/// Default look for a category auto-created during import - the same
/// neutral gray/bucket glyph the "Other" category already uses, so an
/// unrecognized name never clashes with the curated palette (see
/// categoryVisual in ui/theme/category_visuals.dart).
const _defaultCategoryColor = '#78909C';
const _defaultCategoryIcon = 'category';

/// Parses and imports a CSV of transactions. Backs Settings > Data >
/// "Backup & restore" > "Restore from CSV".
class CsvImportService {
  const CsvImportService();

  /// Parses [csvContent] and inserts every valid row via the repos,
  /// auto-creating any category that doesn't already exist by name (case
  /// insensitive). Never throws for bad data - malformed or unsaveable rows
  /// are counted in the returned summary instead. No file IO or platform
  /// calls, so it's directly testable against an in-memory database.
  Future<CsvImportSummary> importCsv({
    required String csvContent,
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
  }) async {
    final parsed = parseTransactionsCsv(csvContent);
    final issues = [...parsed.issues];

    final categories = await categoryRepository.getAll();
    final categoryIdByName = {
      for (final c in categories) c.name.trim().toLowerCase(): c.id,
    };
    var nextSortOrder = categories.isEmpty
        ? 0
        : categories.map((c) => c.sortOrder).reduce((a, b) => a > b ? a : b) +
              1;

    final accountIdByName = {
      for (final a in await accountRepository.getAll())
        a.name.trim().toLowerCase(): a.id,
    };

    var imported = 0;
    var categoriesCreated = 0;

    for (final entry in parsed.rows) {
      final row = entry.row;
      try {
        final key = row.categoryName.trim().toLowerCase();
        var categoryId = categoryIdByName[key];
        if (categoryId == null) {
          categoryId = await categoryRepository.create(
            CategoriesCompanion.insert(
              name: row.categoryName.trim(),
              color: _defaultCategoryColor,
              icon: _defaultCategoryIcon,
              kind: row.type == TransactionType.expense
                  ? CategoryKind.expense
                  : CategoryKind.income,
              sortOrder: Value(nextSortOrder++),
            ),
          );
          categoryIdByName[key] = categoryId;
          categoriesCreated++;
        }

        final accountId = row.accountName == null
            ? null
            : accountIdByName[row.accountName!.trim().toLowerCase()];

        await transactionRepository.create(
          TransactionsCompanion.insert(
            amountPaise: row.amountPaise,
            type: row.type,
            categoryId: categoryId,
            accountId: Value(accountId),
            payee: Value(row.payee),
            note: Value(row.note),
            occurredAt: row.occurredAt,
          ),
        );
        imported++;
      } catch (_) {
        // A row that parsed fine but failed to save (e.g. an unexpected
        // constraint violation) shouldn't abort the rest of the import.
        issues.add(
          CsvRowIssue(rowNumber: entry.rowNumber, reason: 'could not be saved'),
        );
      }
    }

    return CsvImportSummary(
      importedCount: imported,
      categoriesCreated: categoriesCreated,
      skipped: issues,
    );
  }

  /// Opens the file picker for a .csv file and delegates to [importCsv].
  /// Returns null if the user cancels. Reads the picked file as in-memory
  /// bytes (`withData: true`) rather than a filesystem path - the same code
  /// path works on every platform file_picker supports, web included,
  /// where there's no path to read from. Platform-channel call - not
  /// unit-tested, exercised manually.
  Future<CsvImportSummary?> pickAndImportCsv({
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );
    final bytes = result?.files.single.bytes;
    if (bytes == null) return null;

    final content = utf8.decode(bytes);
    return importCsv(
      csvContent: content,
      transactionRepository: transactionRepository,
      categoryRepository: categoryRepository,
      accountRepository: accountRepository,
    );
  }
}
