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

  /// Rows that exactly matched a transaction already in the database and
  /// were skipped rather than inserted a second time. Surfaced to the user
  /// so a skip is never silent - see [CsvImportService.importCsv].
  final int duplicatesSkipped;

  const CsvImportSummary({
    required this.importedCount,
    required this.categoriesCreated,
    required this.skipped,
    this.duplicatesSkipped = 0,
  });

  /// Every row that did not become a transaction: refused ones plus
  /// duplicates.
  int get totalSkipped => skipped.length + duplicatesSkipped;

  /// [skipped] grouped by reason, in the order each reason first appeared,
  /// with the row numbers it applies to (0 = not tied to a row).
  Map<String, List<int>> get skippedByReason {
    final byReason = <String, List<int>>{};
    for (final issue in skipped) {
      byReason.putIfAbsent(issue.reason, () => []).add(issue.rowNumber);
    }
    return byReason;
  }

  /// The report shown after an import: what was imported, and how many rows
  /// were skipped, grouped by why, with the row numbers to look at.
  String describe() {
    String rows(int n) => '$n row${n == 1 ? '' : 's'}';
    final lines = <String>[
      'Imported $importedCount transaction${importedCount == 1 ? '' : 's'}.',
    ];
    if (categoriesCreated > 0) {
      lines.add(
        'Created $categoriesCreated new '
        'categor${categoriesCreated == 1 ? 'y' : 'ies'}.',
      );
    }
    if (totalSkipped > 0) {
      lines.add('Skipped ${rows(totalSkipped)}:');
      if (duplicatesSkipped > 0) {
        // Never silent: two identical purchases on one day look exactly
        // like a re-imported row, so the user has to be told.
        lines.add('- ${rows(duplicatesSkipped)}: already in Stax');
      }
      const maxRowsNamed = 5;
      skippedByReason.forEach((reason, rowNumbers) {
        final numbered = rowNumbers.where((n) => n > 0).toList();
        if (numbered.isEmpty) {
          lines.add('- $reason');
          return;
        }
        final named = numbered.take(maxRowsNamed).join(', ');
        final more = numbered.length - maxRowsNamed;
        lines.add(
          '- ${rows(numbered.length)}: $reason '
          '(row${numbered.length == 1 ? '' : 's'} $named'
          '${more > 0 ? ' and $more more' : ''})',
        );
      });
    }
    return lines.join('\n');
  }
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
  ///
  /// Re-importing a file is a no-op rather than a doubling: a row whose
  /// date, amount, type, category, payee and note all match a transaction
  /// already present is skipped and counted in
  /// [CsvImportSummary.duplicatesSkipped]. Two genuinely identical
  /// purchases on the same day are indistinguishable from a re-import, so
  /// the count is surfaced rather than hidden - previously a second import
  /// of the same file silently doubled every transaction, corrupting every
  /// total, budget and report.
  ///
  /// The whole import runs inside one database transaction, so an
  /// interruption partway through rolls back instead of leaving a
  /// half-imported file that nothing can detect afterward.
  Future<CsvImportSummary> importCsv({
    required String csvContent,
    required TransactionRepository transactionRepository,
    required CategoryRepository categoryRepository,
    required AccountRepository accountRepository,
    required AppDatabase database,
  }) async {
    final parsed = parseTransactionsCsv(csvContent);
    final issues = [...parsed.issues];

    // Fingerprints of what's already stored, so a re-import can recognise
    // its own rows. Built once up front rather than queried per row.
    final existingFingerprints = {
      for (final t in await transactionRepository.getAll())
        _fingerprint(
          occurredAt: t.occurredAt,
          amountPaise: t.amountPaise,
          type: t.type,
          categoryId: t.categoryId,
          payee: t.payee,
          note: t.note,
        ),
    };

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
    var duplicates = 0;

    // One transaction around the whole loop: tens of thousands of
    // individually-autocommitted inserts is a known SQLite performance
    // cliff, and an interruption partway through previously left rows
    // permanently committed with no way to tell the import was incomplete.
    await database.transaction(() async {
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

          final fingerprint = _fingerprint(
            occurredAt: row.occurredAt,
            amountPaise: row.amountPaise,
            type: row.type,
            categoryId: categoryId,
            payee: row.payee,
            note: row.note,
          );
          if (!existingFingerprints.add(fingerprint)) {
            // Already present - either a re-import of the same file, or a
            // file with repeated rows. Counted, not silently dropped.
            duplicates++;
            continue;
          }

          await transactionRepository.create(
            TransactionsCompanion.insert(
              amountPaise: row.amountPaise,
              type: row.type,
              categoryId: categoryId,
              accountId: Value(accountId),
              payee: Value(row.payee),
              note: Value(row.note),
              occurredAt: row.occurredAt,
              source: Value(row.source),
            ),
          );
          imported++;
        } catch (_) {
          // A row that parsed fine but failed to save (e.g. an unexpected
          // constraint violation) shouldn't abort the rest of the import.
          issues.add(
            CsvRowIssue(
              rowNumber: entry.rowNumber,
              reason: 'could not be saved',
            ),
          );
        }
      }
    });

    return CsvImportSummary(
      importedCount: imported,
      categoriesCreated: categoriesCreated,
      skipped: issues,
      duplicatesSkipped: duplicates,
    );
  }

  /// Identity of a transaction for duplicate detection. Deliberately
  /// excludes accountId - a CSV whose account name doesn't match anything
  /// imports with a null account, and re-importing it shouldn't then look
  /// like a different transaction.
  String _fingerprint({
    required DateTime occurredAt,
    required int amountPaise,
    required TransactionType type,
    required int categoryId,
    required String? payee,
    required String? note,
  }) =>
      '${occurredAt.toIso8601String()}|$amountPaise|${type.index}'
      '|$categoryId|${payee ?? ''}|${note ?? ''}';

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
    required AppDatabase database,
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
      database: database,
    );
  }
}
