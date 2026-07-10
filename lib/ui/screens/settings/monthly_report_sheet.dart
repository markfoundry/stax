import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/monthly_report_service.dart';
import '../../../state/database_providers.dart';
import '../../../state/settings_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/pressable_scale.dart';

/// Month picker + "include all transactions" toggle + generate action for
/// the monthly PDF report. Opened from Settings > Data via showModalBottomSheet.
class MonthlyReportSheet extends ConsumerStatefulWidget {
  const MonthlyReportSheet({super.key});

  @override
  ConsumerState<MonthlyReportSheet> createState() => _MonthlyReportSheetState();
}

class _MonthlyReportSheetState extends ConsumerState<MonthlyReportSheet> {
  late MonthKey _selectedMonth = currentMonthKey();
  bool _includeTransactions = false;
  bool _generating = false;

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final currency = ref.read(activeCurrencyProvider);
      final displayName = ref.read(settingsProvider).value?.displayName;
      final data = await const MonthlyReportService().buildReportData(
        year: _selectedMonth.year,
        month: _selectedMonth.month,
        transactionRepository: ref.read(transactionRepositoryProvider),
        budgetRepository: ref.read(budgetRepositoryProvider),
        categoryRepository: ref.read(categoryRepositoryProvider),
        currency: currency,
        displayName: displayName,
        includeTransactions: _includeTransactions,
      );
      await const MonthlyReportService().shareReport(data);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) _showMessage('Could not generate report: $e');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final months = _recentMonths(12);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Export monthly report',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'A PDF of spend, budgets and trend for one month.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.ink3,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'MONTH',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: colors.ink3,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final month in months)
                    _MonthChip(
                      month: month,
                      selected: month == _selectedMonth,
                      onTap: () => setState(() => _selectedMonth = month),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              _IncludeTransactionsToggle(
                value: _includeTransactions,
                onChanged: (value) =>
                    setState(() => _includeTransactions = value),
              ),
              const SizedBox(height: 20),
              PressableScale(
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: colors.brand,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      key: const ValueKey('monthly-report-generate-btn'),
                      onTap: _generating ? null : _generate,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Center(
                          child: _generating
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.brandOn,
                                  ),
                                )
                              : Text(
                                  'Generate report',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: colors.brandOn,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trailing 12 calendar months ending at the current one, newest first.
List<MonthKey> _recentMonths(int count) {
  final now = DateTime.now();
  return [
    for (var i = 0; i < count; i++)
      () {
        final d = DateTime(now.year, now.month - i);
        return (year: d.year, month: d.month);
      }(),
  ];
}

class _MonthChip extends StatelessWidget {
  final MonthKey month;
  final bool selected;
  final VoidCallback onTap;

  const _MonthChip({
    required this.month,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      key: ValueKey('monthly-report-month-${month.year}-${month.month}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? colors.brand : colors.card2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '${monthShortName(month.month)} ${month.year}',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? colors.brandOn : colors.ink2,
          ),
        ),
      ),
    );
  }
}

class _IncludeTransactionsToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _IncludeTransactionsToggle({
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.only(left: 14, right: 6, top: 8, bottom: 8),
      decoration: BoxDecoration(
        color: colors.card2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Include all transactions',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Adds a dated list at the end of the report',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.ink3,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: const ValueKey('monthly-report-include-transactions-switch'),
            value: value,
            onChanged: onChanged,
            activeThumbColor: colors.brand,
            activeTrackColor: colors.brandSoft,
          ),
        ],
      ),
    );
  }
}
