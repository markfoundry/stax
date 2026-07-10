import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/local/daos/budget_repository.dart';
import '../data/local/daos/category_repository.dart';
import '../data/local/daos/transaction_repository.dart';
import '../data/local/enums.dart';
import '../data/local/models/query_results.dart';
import '../ui/utils/currency.dart';
import '../ui/utils/formatters.dart';

/// One payee's total spend within the report's month - backs "Top payees".
class PayeeSpend {
  final String payee;
  final int totalPaise;

  const PayeeSpend({required this.payee, required this.totalPaise});
}

/// One row of the optional full-ledger appendix - a transaction joined with
/// its category name so the PDF table never has to look it up itself.
class ReportTransactionRow {
  final DateTime occurredAt;
  final TransactionType type;
  final int amountPaise;
  final String categoryName;
  final String? payee;

  const ReportTransactionRow({
    required this.occurredAt,
    required this.type,
    required this.amountPaise,
    required this.categoryName,
    required this.payee,
  });
}

/// Everything the monthly PDF report needs, aggregated from the repos in one
/// pass - pure data, no widgets, so [MonthlyReportService.buildReportData]
/// is directly testable and [MonthlyReportService.buildDocument] stays a
/// thin rendering layer on top of it.
class MonthlyReportData {
  final int year;
  final int month;
  final String? displayName;
  final Currency currency;

  final int totalSpentPaise;
  final int totalIncomePaise;

  /// Expense-only, largest first (see [TransactionRepository.spendByCategoryForMonth]).
  final List<CategorySpend> categoryBreakdown;

  /// Null when no overall budget is set for the month.
  final BudgetVsSpent? overallBudget;

  /// Per-category budgets, most-used-first (same order as the Budgets screen).
  final List<BudgetVsSpent> categoryBudgets;

  /// Biggest spenders first, capped at [MonthlyReportService.topPayeeCount].
  final List<PayeeSpend> topPayees;

  /// Trailing 6 months of expense totals ending at this report's month.
  final List<MonthSpend> sixMonthTrend;

  /// Populated only when the export dialog's "include all transactions"
  /// toggle is on; empty otherwise, so the PDF just omits the ledger section.
  final List<ReportTransactionRow> transactions;

  int get netPaise => totalIncomePaise - totalSpentPaise;

  const MonthlyReportData({
    required this.year,
    required this.month,
    required this.displayName,
    required this.currency,
    required this.totalSpentPaise,
    required this.totalIncomePaise,
    required this.categoryBreakdown,
    required this.overallBudget,
    required this.categoryBudgets,
    required this.topPayees,
    required this.sixMonthTrend,
    required this.transactions,
  });
}

/// Builds and shares the monthly analytics PDF. Backs Settings > Data >
/// "Export monthly report (PDF)".
class MonthlyReportService {
  const MonthlyReportService();

  static const topPayeeCount = 5;

  /// Pure data assembly, no PDF/file IO - directly testable against an
  /// in-memory database, same shape as CsvExportService.buildCsv.
  Future<MonthlyReportData> buildReportData({
    required int year,
    required int month,
    required TransactionRepository transactionRepository,
    required BudgetRepository budgetRepository,
    required CategoryRepository categoryRepository,
    required Currency currency,
    String? displayName,
    bool includeTransactions = false,
  }) async {
    final totalSpent = await transactionRepository.totalSpentForMonth(
      year,
      month,
    );
    final totalIncome = await transactionRepository.totalIncomeForMonth(
      year,
      month,
    );
    final categoryBreakdown = await transactionRepository
        .spendByCategoryForMonth(year, month);
    final budgets = await budgetRepository.budgetVsSpentForMonth(year, month);
    final trend = await transactionRepository.monthlyTotals(
      year,
      month,
      TransactionType.expense,
    );
    // One-shot read off the same watch() stream the UI uses - there's no
    // dedicated Future-returning "transactions in month" query, and drift's
    // NativeDatabase always emits its first snapshot immediately.
    final monthTransactions = await transactionRepository
        .transactionsForMonth(year, month)
        .first;

    BudgetVsSpent? overallBudget;
    final categoryBudgets = <BudgetVsSpent>[];
    for (final b in budgets) {
      if (b.categoryId == null) {
        overallBudget = b;
      } else {
        categoryBudgets.add(b);
      }
    }
    // Closest-to-limit first, matching the Budgets screen's own ordering.
    categoryBudgets.sort((a, b) {
      final fa = a.budgetedPaise > 0 ? a.spentPaise / a.budgetedPaise : 0.0;
      final fb = b.budgetedPaise > 0 ? b.spentPaise / b.budgetedPaise : 0.0;
      return fb.compareTo(fa);
    });

    final payeeTotals = <String, int>{};
    for (final t in monthTransactions) {
      if (t.type != TransactionType.expense) continue;
      final payee = t.payee?.trim();
      if (payee == null || payee.isEmpty) continue;
      payeeTotals.update(
        payee,
        (v) => v + t.amountPaise,
        ifAbsent: () => t.amountPaise,
      );
    }
    final topPayees =
        payeeTotals.entries
            .map((e) => PayeeSpend(payee: e.key, totalPaise: e.value))
            .toList()
          ..sort((a, b) => b.totalPaise.compareTo(a.totalPaise));

    var transactionRows = const <ReportTransactionRow>[];
    if (includeTransactions) {
      final categoryNames = {
        for (final c in await categoryRepository.getAll()) c.id: c.name,
      };
      transactionRows = [
        for (final t in monthTransactions)
          ReportTransactionRow(
            occurredAt: t.occurredAt,
            type: t.type,
            amountPaise: t.amountPaise,
            categoryName: categoryNames[t.categoryId] ?? 'Other',
            payee: t.payee,
          ),
      ];
    }

    return MonthlyReportData(
      year: year,
      month: month,
      displayName: displayName,
      currency: currency,
      totalSpentPaise: totalSpent,
      totalIncomePaise: totalIncome,
      categoryBreakdown: categoryBreakdown,
      overallBudget: overallBudget,
      categoryBudgets: categoryBudgets,
      topPayees: topPayees.take(topPayeeCount).toList(),
      sixMonthTrend: trend,
      transactions: transactionRows,
    );
  }

  /// Renders [data] into a PDF document. Thin on purpose - every number is
  /// already computed by [buildReportData]; this only lays widgets out.
  /// Not unit-tested (same as CsvExportService.shareCsv/BackupService.shareBackup)
  /// - exercised manually.
  Future<pw.Document> buildDocument(MonthlyReportData data) async {
    // Helvetica (the pdf package's built-in base14 font) has no glyph for
    // the rupee sign or formatters.dart's proper minus sign (U+2212) -
    // Nunito, already bundled for the app UI, covers both as a fallback.
    final fallback = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Nunito-Variable.ttf'),
    );
    final theme = pw.ThemeData.withFont(
      base: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
      fontFallback: [fallback],
    );
    final doc = pw.Document(theme: theme);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 36, 32, 32),
        header: (context) => _runningHeader(data),
        footer: (context) => _footer(context),
        build: (context) => [
          _reportHeader(data),
          pw.SizedBox(height: 18),
          _summaryRow(data),
          pw.SizedBox(height: 22),
          _sectionTitle('Category breakdown'),
          _categoryBreakdown(data),
          pw.SizedBox(height: 22),
          _sectionTitle('Budget status'),
          _budgetStatus(data),
          if (data.topPayees.isNotEmpty) ...[
            pw.SizedBox(height: 22),
            _sectionTitle('Top payees'),
            _topPayees(data),
          ],
          pw.SizedBox(height: 22),
          _sectionTitle('6-month trend'),
          _trendChart(data),
          if (data.transactions.isNotEmpty) ...[
            pw.SizedBox(height: 22),
            _sectionTitle('All transactions'),
            _transactionsTable(data, context),
          ],
        ],
      ),
    );

    return doc;
  }

  Future<Uint8List> buildPdfBytes(MonthlyReportData data) async {
    final doc = await buildDocument(data);
    return doc.save();
  }

  /// Builds the PDF and opens the native share sheet - platform-channel
  /// call, exercised manually like the CSV/backup exports.
  Future<void> shareReport(MonthlyReportData data) async {
    final bytes = await buildPdfBytes(data);
    final filename =
        'stax_report_${monthShortName(data.month).toLowerCase()}_${data.year}.pdf';
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }
}

// --- Design tokens -----------------------------------------------------
//
// Sourced from StaxColors.light (app_colors.dart) since the page itself is a
// printable white surface, except [_lime]/[_limeOn] which pull the dark
// theme's vivid accent - the exact `#a3e635` the design brief calls for -
// used only for small fills/badges where a dark-on-lime pairing keeps text
// readable.

const _lime = PdfColor.fromInt(0xFFA3E635);
const _limeOn = PdfColor.fromInt(0xFF0C1400);
const _indigo = PdfColor.fromInt(0xFF4A3AA7);
const _ink = PdfColor.fromInt(0xFF141410);
const _ink2 = PdfColor.fromInt(0xFF5C5B56);
const _ink3 = PdfColor.fromInt(0xFF8B8A83);
const _line = PdfColor.fromInt(0xFFE6E6DF);
const _card2 = PdfColor.fromInt(0xFFF1F1EC);
const _goodInk = PdfColor.fromInt(0xFF0A7F0A);
const _warn = PdfColor.fromInt(0xFFC98500);
const _crit = PdfColor.fromInt(0xFFD03B3B);

// --- Section builders ----------------------------------------------------

pw.Widget _runningHeader(MonthlyReportData data) {
  return pw.Column(
    children: [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Stax',
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 11,
              color: _ink2,
            ),
          ),
          pw.Text(
            '${monthFullName(data.month)} ${data.year} report',
            style: pw.TextStyle(fontSize: 10, color: _ink3),
          ),
        ],
      ),
      pw.SizedBox(height: 6),
      pw.Container(height: 1.5, color: _lime),
    ],
  );
}

pw.Widget _footer(pw.Context context) {
  final now = DateTime.now();
  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(
        'Generated ${now.day} ${monthShortName(now.month)} ${now.year}',
        style: pw.TextStyle(fontSize: 8.5, color: _ink3),
      ),
      pw.Text(
        'Page ${context.pageNumber} of ${context.pagesCount}',
        style: pw.TextStyle(fontSize: 8.5, color: _ink3),
      ),
    ],
  );
}

pw.Widget _reportHeader(MonthlyReportData data) {
  final displayName = data.displayName?.trim();
  return pw.Padding(
    padding: const pw.EdgeInsets.only(top: 10),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Container(
                  width: 24,
                  height: 24,
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(
                    color: _lime,
                    borderRadius: pw.BorderRadius.circular(7),
                  ),
                  child: pw.Text(
                    'S',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 13,
                      color: _limeOn,
                    ),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  'Stax',
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 15,
                    color: _ink,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),
            pw.Text(
              'Monthly report',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 22,
                color: _ink,
              ),
            ),
          ],
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            _pill('${monthFullName(data.month)} ${data.year}'),
            pw.SizedBox(height: 8),
            if (displayName != null && displayName.isNotEmpty)
              pw.Text(
                displayName,
                style: pw.TextStyle(fontSize: 10.5, color: _ink2),
              ),
            pw.Text(
              '${data.currency.code} · ${data.currency.symbol}',
              style: pw.TextStyle(fontSize: 9.5, color: _ink3),
            ),
          ],
        ),
      ],
    ),
  );
}

pw.Widget _summaryRow(MonthlyReportData data) {
  final netPositive = data.netPaise >= 0;
  return pw.Row(
    children: [
      pw.Expanded(
        child: _statTile(
          'Total spent',
          formatRupees(data.totalSpentPaise, currency: data.currency),
          _ink,
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Expanded(
        child: _statTile(
          'Total income',
          formatRupees(data.totalIncomePaise, currency: data.currency),
          _goodInk,
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Expanded(
        child: _statTile(
          'Net',
          formatSignedRupees(
            data.netPaise.abs(),
            isIncome: netPositive,
            currency: data.currency,
          ),
          netPositive ? _goodInk : _crit,
        ),
      ),
    ],
  );
}

pw.Widget _statTile(String label, String value, PdfColor valueColor) {
  return pw.Container(
    padding: const pw.EdgeInsets.all(12),
    decoration: pw.BoxDecoration(
      color: _card2,
      borderRadius: pw.BorderRadius.circular(12),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label.toUpperCase(),
          style: pw.TextStyle(fontSize: 8, color: _ink3, letterSpacing: 0.4),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontWeight: pw.FontWeight.bold,
            fontSize: 15,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}

pw.Widget _categoryBreakdown(MonthlyReportData data) {
  if (data.categoryBreakdown.isEmpty) {
    return _emptyNote('No expenses this month.');
  }
  return pw.Column(
    children: [
      for (final row in data.categoryBreakdown)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: _categoryRow(row, data.totalSpentPaise, data.currency),
        ),
    ],
  );
}

pw.Widget _categoryRow(
  CategorySpend spend,
  int totalSpentPaise,
  Currency currency,
) {
  final color = _colorFromHex(spend.categoryColor);
  final pct = pctOf(spend.totalPaise, totalSpentPaise);
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        children: [
          _dot(color),
          pw.SizedBox(width: 6),
          pw.Expanded(
            child: pw.Text(
              spend.categoryName,
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10.5,
                color: _ink,
              ),
            ),
          ),
          pw.Text(
            '$pct% · ${formatRupees(spend.totalPaise, currency: currency)}',
            style: pw.TextStyle(fontSize: 10, color: _ink2),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      _bar(pct / 100, color: color),
    ],
  );
}

pw.Widget _budgetStatus(MonthlyReportData data) {
  if (data.overallBudget == null && data.categoryBudgets.isEmpty) {
    return _emptyNote('No budgets set for this month.');
  }
  return pw.Column(
    children: [
      _overallBudgetRow(data.overallBudget, data.currency),
      if (data.categoryBudgets.isNotEmpty) ...[
        pw.SizedBox(height: 12),
        for (final b in data.categoryBudgets)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 10),
            child: _categoryBudgetRow(b, data.currency),
          ),
      ],
    ],
  );
}

pw.Widget _overallBudgetRow(BudgetVsSpent? overall, Currency currency) {
  if (overall == null || overall.budgetedPaise <= 0) {
    return _emptyNote('No overall budget set.');
  }
  final fraction = overall.spentPaise / overall.budgetedPaise;
  final isOver = overall.isOverBudget;
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              'Overall',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 11,
                color: _ink,
              ),
            ),
          ),
          pw.Text(
            '${formatRupees(overall.spentPaise, currency: currency)} / '
            '${formatRupees(overall.budgetedPaise, currency: currency)}',
            style: pw.TextStyle(fontSize: 10, color: _ink2),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      _bar(fraction, color: _indigo),
      pw.SizedBox(height: 3),
      pw.Text(
        isOver ? 'Over budget' : 'On track',
        style: pw.TextStyle(fontSize: 9, color: isOver ? _crit : _goodInk),
      ),
    ],
  );
}

pw.Widget _categoryBudgetRow(BudgetVsSpent budget, Currency currency) {
  final fraction = budget.budgetedPaise > 0
      ? budget.spentPaise / budget.budgetedPaise
      : 0.0;
  final isOver = budget.isOverBudget;
  final isWarn = !isOver && fraction >= 0.8;
  final barColor = isOver ? _crit : (isWarn ? _warn : _indigo);

  final String note;
  final PdfColor noteColor;
  if (isOver) {
    note =
        'Over by ${formatRupees(budget.spentPaise - budget.budgetedPaise, currency: currency)}';
    noteColor = _crit;
  } else if (isWarn) {
    note = '${(fraction * 100).round()}% used';
    noteColor = _warn;
  } else {
    note = '${formatRupees(budget.remainingPaise, currency: currency)} left';
    noteColor = _ink3;
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              budget.categoryName ?? 'Category',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10.5,
                color: _ink,
              ),
            ),
          ),
          pw.Text(
            '${formatRupees(budget.spentPaise, currency: currency)} / '
            '${formatRupees(budget.budgetedPaise, currency: currency)}',
            style: pw.TextStyle(fontSize: 10, color: _ink2),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      _bar(fraction, color: barColor),
      pw.SizedBox(height: 3),
      pw.Text(note, style: pw.TextStyle(fontSize: 9, color: noteColor)),
    ],
  );
}

pw.Widget _topPayees(MonthlyReportData data) {
  final payees = data.topPayees;
  return pw.Column(
    children: [
      for (var i = 0; i < payees.length; i++)
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 7),
          decoration: i == payees.length - 1
              ? null
              : const pw.BoxDecoration(
                  border: pw.Border(bottom: pw.BorderSide(color: _line)),
                ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '${i + 1}. ${payees[i].payee}',
                style: pw.TextStyle(fontSize: 10.5, color: _ink),
              ),
              pw.Text(
                formatRupees(payees[i].totalPaise, currency: data.currency),
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10.5,
                  color: _ink2,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

pw.Widget _trendChart(MonthlyReportData data) {
  final months = data.sixMonthTrend;
  if (months.isEmpty) return _emptyNote('Not enough data yet.');

  final maxValue = months.fold<int>(
    0,
    (m, e) => e.totalPaise > m ? e.totalPaise : m,
  );
  final lastIndex = months.length - 1;
  const chartHeight = 70.0;

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      for (var i = 0; i < months.length; i++)
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 3),
            child: pw.Column(
              children: [
                pw.Text(
                  formatRupeesCompact(
                    months[i].totalPaise,
                    currency: data.currency,
                  ),
                  style: pw.TextStyle(fontSize: 7.5, color: _ink2),
                ),
                pw.SizedBox(height: 3),
                pw.Container(
                  height:
                      6 +
                      (maxValue > 0 ? months[i].totalPaise / maxValue : 0) *
                          chartHeight,
                  decoration: pw.BoxDecoration(
                    color: i == lastIndex ? _lime : _indigo,
                    borderRadius: pw.BorderRadius.circular(3),
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  monthShortName(months[i].month),
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: i == lastIndex
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                    color: i == lastIndex ? _ink : _ink3,
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

pw.Widget _transactionsTable(MonthlyReportData data, pw.Context context) {
  return pw.TableHelper.fromTextArray(
    context: context,
    headers: ['Date', 'Category', 'Payee', 'Amount'],
    data: [
      for (final t in data.transactions)
        [
          _absoluteDayLabel(t.occurredAt),
          t.categoryName,
          t.payee ?? '—',
          formatSignedRupees(
            t.amountPaise,
            isIncome: t.type == TransactionType.income,
            currency: data.currency,
          ),
        ],
    ],
    border: null,
    headerDecoration: const pw.BoxDecoration(color: _ink),
    headerStyle: pw.TextStyle(
      fontWeight: pw.FontWeight.bold,
      fontSize: 9,
      color: PdfColors.white,
    ),
    headerPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    cellStyle: pw.TextStyle(fontSize: 9, color: _ink2),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    oddRowDecoration: const pw.BoxDecoration(color: _card2),
    cellAlignments: const {3: pw.Alignment.centerRight},
    headerAlignments: const {3: pw.Alignment.centerRight},
    columnWidths: const {
      0: pw.FixedColumnWidth(56),
      1: pw.FlexColumnWidth(2),
      2: pw.FlexColumnWidth(2.4),
      3: pw.FixedColumnWidth(72),
    },
  );
}

// --- Small shared helpers -------------------------------------------------

pw.Widget _sectionTitle(String title) {
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        title,
        style: pw.TextStyle(
          fontWeight: pw.FontWeight.bold,
          fontSize: 13,
          color: _ink,
        ),
      ),
      pw.SizedBox(height: 5),
      pw.Container(width: 26, height: 2.5, color: _lime),
      pw.SizedBox(height: 10),
    ],
  );
}

pw.Widget _emptyNote(String text) =>
    pw.Text(text, style: pw.TextStyle(fontSize: 10, color: _ink3));

pw.Widget _pill(String text) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: pw.BoxDecoration(
      color: _lime,
      // A radius proportionate to the pill's own (small) height - unlike
      // Flutter/Skia, the pdf package's arc math doesn't clamp a radius
      // that exceeds the box size, which rendered as a stray page-spanning
      // shape in manual testing when this was circular(999).
      borderRadius: pw.BorderRadius.circular(12),
    ),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontWeight: pw.FontWeight.bold,
        fontSize: 10,
        color: _limeOn,
      ),
    ),
  );
}

pw.Widget _dot(PdfColor color) => pw.Container(
  width: 7,
  height: 7,
  decoration: pw.BoxDecoration(color: color, shape: pw.BoxShape.circle),
);

/// Flat, pill-shaped progress track + fill - the PDF counterpart of
/// lib/ui/widgets/progress_bar.dart. Built from two flexed containers
/// (rounded only on their outer edge) rather than pw.ClipRRect, which
/// mis-rendered as a stray diagonal fill across the page in manual testing.
pw.Widget _bar(double fraction, {required PdfColor color, double height = 6}) {
  const resolution = 1000;
  final filled = (fraction.clamp(0.0, 1.0) * resolution).round().clamp(
    1,
    resolution - 1,
  );
  final radius = pw.Radius.circular(height / 2);
  return pw.Row(
    children: [
      pw.Expanded(
        flex: filled,
        child: pw.Container(
          height: height,
          decoration: pw.BoxDecoration(
            color: color,
            borderRadius: pw.BorderRadius.only(
              topLeft: radius,
              bottomLeft: radius,
            ),
          ),
        ),
      ),
      pw.Expanded(
        flex: resolution - filled,
        child: pw.Container(
          height: height,
          decoration: pw.BoxDecoration(
            color: _card2,
            borderRadius: pw.BorderRadius.only(
              topRight: radius,
              bottomRight: radius,
            ),
          ),
        ),
      ),
    ],
  );
}

/// Category colors are always stored as `#RRGGBB` (tables.dart), but this
/// falls back rather than throwing for anything hand-edited into a bad shape.
PdfColor _colorFromHex(String hex) {
  try {
    return PdfColor.fromHex(hex);
  } catch (_) {
    return _indigo;
  }
}

/// Absolute day label ("9 Jul") for the transactions table - deliberately
/// not formatters.dart's formatDayLabel/formatRelativeTime, which print
/// "Today"/"Yesterday" relative to now and would go stale the moment this
/// PDF is reopened on a later day.
String _absoluteDayLabel(DateTime date) =>
    '${date.day} ${monthShortName(date.month)}';
