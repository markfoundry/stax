import 'dart:ui' show Color, Size;

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../data/local/daos/budget_repository.dart';
import '../data/local/daos/transaction_repository.dart';
import '../data/local/models/query_results.dart';
import '../state/transaction_providers.dart' show currentMonthKey;
import '../ui/theme/app_colors.dart';
import '../ui/theme/category_visuals.dart';
import '../ui/utils/currency.dart';
import '../ui/utils/formatters.dart';
import 'home_widget_sparkline.dart';

/// "2026-11": the `widget_month` stamp Kotlin's WidgetMonth checks.
String widgetMonthStamp(({int year, int month}) m) =>
    '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}';

/// Pushes this month's numbers to Stax's Android home-screen widgets via the
/// home_widget plugin's SharedPreferences bridge:
///
/// - "This Month", 4x2 ([ThisMonthWidgetProvider][kt-month]) and 2x2
///   ([ThisMonthCompactWidgetProvider][kt-month-cmp])
/// - "Compact" overall-budget readout, 2x1 ([BudgetCompactWidgetProvider][kt-budget])
///   and 2x2 ([BudgetCompactSquareWidgetProvider][kt-budget-sq])
/// - "Spend trend" sparkline, 4x2 ([SpendTrendWidgetProvider][kt-trend]) and
///   2x2 ([SpendTrendCompactWidgetProvider][kt-trend-cmp])
/// - "Quick add", 4x1 ([QuickAddWidgetProvider][kt-quick]): the most-used
///   expense categories of the last 30 days as one-tap chips
///
/// All currency/percent formatting happens here, reusing the exact same
/// [formatRupees]/[formatRupeesCompact] the in-app screens use, so the
/// native widget code never has to know about paise, rounding, or the ₹
/// symbol - it only ever displays strings this service already finished
/// formatting.
///
/// [kt-month]: android/app/src/main/kotlin/in/stax/stax/ThisMonthWidgetProvider.kt
/// [kt-month-cmp]: android/app/src/main/kotlin/in/stax/stax/ThisMonthCompactWidgetProvider.kt
/// [kt-budget]: android/app/src/main/kotlin/in/stax/stax/BudgetCompactWidgetProvider.kt
/// [kt-budget-sq]: android/app/src/main/kotlin/in/stax/stax/BudgetCompactSquareWidgetProvider.kt
/// [kt-trend]: android/app/src/main/kotlin/in/stax/stax/SpendTrendWidgetProvider.kt
/// [kt-trend-cmp]: android/app/src/main/kotlin/in/stax/stax/SpendTrendCompactWidgetProvider.kt
/// [kt-quick]: android/app/src/main/kotlin/in/stax/stax/QuickAddWidgetProvider.kt
class HomeWidgetService {
  const HomeWidgetService();

  /// The Kotlin package of the providers. It is the Gradle `namespace`, not
  /// the application id (`com.markfoundry.stax`), so the providers are named
  /// in full: [HomeWidget.updateWidget]'s `androidName` would look for
  /// `applicationId.name` and find nothing.
  static const _providerPackage = 'in.stax.stax';

  /// Must match the Kotlin AppWidgetProvider class names exactly.
  static const _thisMonthProvider = 'ThisMonthWidgetProvider';
  static const _thisMonthCompactProvider = 'ThisMonthCompactWidgetProvider';
  static const _budgetCompactProvider = 'BudgetCompactWidgetProvider';
  static const _budgetCompactSquareProvider =
      'BudgetCompactSquareWidgetProvider';
  static const _spendTrendProvider = 'SpendTrendWidgetProvider';
  static const _spendTrendCompactProvider = 'SpendTrendCompactWidgetProvider';
  static const _quickAddProvider = 'QuickAddWidgetProvider';

  /// The "Quick add" chips rank categories by how often they were used in
  /// this many trailing days.
  static const _quickAddDays = 30;

  static const _trendLineColor = Color(0xFF8983F2); // stax_data
  static const _spark4x2Size = Size(220, 54);
  static const _spark2x2Size = Size(80, 34);

  static Future<bool?> _update(String provider) => HomeWidget.updateWidget(
    qualifiedAndroidName: '$_providerPackage.$provider',
  );

  /// Calls [onUri] with the URI of the widget tap that launched the app
  /// (cold start) and of every later tap while it runs (warm start).
  void listenForLaunches(void Function(Uri uri) onUri) {
    void handle(Uri? uri) {
      if (uri != null) onUri(uri);
    }

    HomeWidget.initiallyLaunchedFromHomeWidget()
        .then(handle)
        .catchError(
          (Object e) => debugPrint('HomeWidgetService.listenForLaunches: $e'),
        );
    HomeWidget.widgetClicked.listen(handle);
  }

  /// Recomputes this month's spend/budget state directly from the
  /// repos (not from any cached Riverpod provider - this is called both
  /// before `runApp` in main() and from a provider listener, so it can't
  /// assume a [WidgetRef] is available) and pushes it to every widget.
  ///
  /// The overall (categoryId == null) budget is the only one any widget
  /// shows - matching the home screen's hero card and the Budgets screen's
  /// ring, both of which are scoped to the overall monthly budget too. The
  /// top-3 category split and the spend amount are pushed regardless of
  /// whether that overall budget exists, so "This Month" always has real
  /// content instead of going blank whenever there's no budget set yet.
  Future<void> sync({
    required TransactionRepository transactionRepository,
    required BudgetRepository budgetRepository,
    Currency currency = defaultCurrency,
  }) async {
    final month = currentMonthKey();

    // Independent reads (none depends on another's result) - run together
    // rather than as four sequential round-trips to the local database.
    final results = await Future.wait([
      transactionRepository.totalSpentForMonth(month.year, month.month),
      budgetRepository.budgetVsSpentForMonth(month.year, month.month),
      transactionRepository.spendByCategoryForMonth(month.year, month.month),
      transactionRepository.mostUsedExpenseCategories(
        since: DateTime.now().subtract(const Duration(days: _quickAddDays)),
      ),
    ]);
    final spentPaise = results[0] as int;
    final budgets = results[1] as List<BudgetVsSpent>;
    final topCategories = (results[2] as List<CategorySpend>).take(3).toList();
    final quickCategories = results[3] as List<CategoryUse>;

    BudgetVsSpent? overall;
    for (final b in budgets) {
      if (b.categoryId == null) {
        overall = b;
        break;
      }
    }

    final budgetPaise = overall?.budgetedPaise ?? 0;
    final hasBudget = budgetPaise > 0;
    // The budget figures below leave out entries the user kept outside the
    // budget; the "spent this month" text and the category shares stay the
    // month's total, like the in-app Spent figure.
    final budgetSpentPaise = overall?.spentPaise ?? spentPaise;
    // Clamped the same way the in-app ring clamps it (home_screen.dart's
    // _HeroCardContent): an over-budget month still shows a full ring/bar,
    // with the overage called out separately in the "left" text instead.
    final progress = hasBudget
        ? (budgetSpentPaise / budgetPaise).clamp(0.0, 1.0)
        : 0.0;
    final progressPct = (progress * 100).round();
    // Text uses the true share (113% used), only the bar is clamped.
    final usedPct = hasBudget
        ? (budgetSpentPaise * 100 / budgetPaise).round()
        : 0;
    final isOverBudget = hasBudget && budgetSpentPaise > budgetPaise;
    // Unsigned: the words "left" / "over" carry the sign.
    final remainingPaise = (budgetPaise - budgetSpentPaise).abs();

    try {
      await Future.wait([
        HomeWidget.saveWidgetData<String>(
          'spent_this_month_text',
          formatRupees(spentPaise, currency: currency),
        ),
        // Which calendar month this push describes. Every provider compares
        // it with the clock at bind time and never shows these numbers as
        // another month's (see WidgetMonth / StaxWidgetProvider).
        HomeWidget.saveWidgetData<String>(
          'widget_month',
          widgetMonthStamp(month),
        ),
        HomeWidget.saveWidgetData<String>(
          'widget_month_label',
          monthFullName(month.month),
        ),
        // The budget carries forward, so it is still right on the 1st; the
        // widgets show it on their "Open Stax to update" state.
        HomeWidget.saveWidgetData<String>(
          'budget_total_text',
          hasBudget ? formatRupees(budgetPaise, currency: currency) : '',
        ),
        HomeWidget.saveWidgetData<int>('budget_progress_pct', progressPct),
        HomeWidget.saveWidgetData<bool>('over_budget', isOverBudget),
        HomeWidget.saveWidgetData<String>(
          'budget_percent_text',
          hasBudget ? '$usedPct%' : '—',
        ),
        HomeWidget.saveWidgetData<String>(
          'spent_vs_budget_text',
          !hasBudget
              ? 'No budget set'
              : isOverBudget
              ? '$usedPct% used'
              : '$usedPct% of ${formatRupees(budgetPaise, currency: currency)}',
        ),
        HomeWidget.saveWidgetData<String>(
          'left_text',
          !hasBudget
              ? 'Set a monthly budget in Stax'
              : isOverBudget
              ? '${formatRupees(remainingPaise, currency: currency)} over'
              : '${formatRupees(remainingPaise, currency: currency)} left',
        ),
        HomeWidget.saveWidgetData<String>(
          'left_compact_text',
          !hasBudget
              ? 'No budget'
              : isOverBudget
              ? '${formatRupeesCompact(remainingPaise, currency: currency)} over'
              : '${formatRupeesCompact(remainingPaise, currency: currency)} left',
        ),
        HomeWidget.saveWidgetData<int>('category_count', topCategories.length),
        ..._categoryChipWrites(topCategories, spentPaise),
        HomeWidget.saveWidgetData<int>('qa_count', quickCategories.length),
        ..._quickAddWrites(quickCategories),
      ]);

      await Future.wait([
        _update(_thisMonthProvider),
        _update(_thisMonthCompactProvider),
        _update(_budgetCompactProvider),
        _update(_budgetCompactSquareProvider),
        _update(_quickAddProvider),
      ]);
    } on Exception catch (e) {
      // Widgets are a best-effort surface fed from the main app; a
      // transient platform-channel failure here should never crash the
      // app or block whatever change (a save, a budget edit) triggered it.
      debugPrint('HomeWidgetService.sync: failed to push widget data ($e)');
    }

    // Kept in its own try/catch, deliberately separate from the block
    // above: renderFlutterWidget spins up its own render tree (see the
    // home_widget package's source) and is the one part of this sync that
    // can plausibly fail on its own - e.g. if this runs very early, before
    // the engine's implicit view exists. A failure here should only leave
    // the trend widgets on stale data, never take the reliable text-only
    // widgets synced above down with it.
    try {
      await _syncSpendTrend(
        transactionRepository: transactionRepository,
        month: month,
        spentPaise: spentPaise,
        currency: currency,
      );
      await Future.wait([
        _update(_spendTrendProvider),
        _update(_spendTrendCompactProvider),
      ]);
    } on Exception catch (e) {
      debugPrint(
        'HomeWidgetService.sync: failed to push spend-trend widget data ($e)',
      );
    }
  }

  /// Renders the daily-spend sparkline (in both widget sizes) and pushes
  /// the month-over-month delta text/color for the "Spend trend" widget.
  Future<void> _syncSpendTrend({
    required TransactionRepository transactionRepository,
    required ({int year, int month}) month,
    required int spentPaise,
    required Currency currency,
  }) async {
    final daily = await transactionRepository.dailySpendForMonth(
      month.year,
      month.month,
    );
    final today = DateTime.now().day.clamp(1, daily.length);
    final soFar = daily.sublist(0, today);

    final lastMonth = DateTime(month.year, month.month - 1);
    final lastMonthTotalPaise = await transactionRepository.totalSpentForMonth(
      lastMonth.year,
      lastMonth.month,
    );

    final String deltaText;
    final String direction;
    if (lastMonthTotalPaise == 0) {
      deltaText = spentPaise == 0 ? 'No spend yet' : 'New';
      direction = 'flat';
    } else {
      final deltaPct =
          (((spentPaise - lastMonthTotalPaise) / lastMonthTotalPaise) * 100)
              .round();
      if (deltaPct > 0) {
        deltaText = '↑$deltaPct%';
        direction = 'up';
      } else if (deltaPct < 0) {
        deltaText = '↓${deltaPct.abs()}%';
        direction = 'down';
      } else {
        deltaText = '0%';
        direction = 'flat';
      }
    }

    await Future.wait([
      HomeWidget.renderFlutterWidget(
        HomeWidgetSparkline(
          values: soFar,
          lineColor: _trendLineColor,
          size: _spark4x2Size,
        ),
        key: 'trend_spark_4x2',
        logicalSize: _spark4x2Size,
        pixelRatio: 3,
      ),
      HomeWidget.renderFlutterWidget(
        HomeWidgetSparkline(
          values: soFar,
          lineColor: _trendLineColor,
          size: _spark2x2Size,
        ),
        key: 'trend_spark_2x2',
        logicalSize: _spark2x2Size,
        pixelRatio: 3,
      ),
      HomeWidget.saveWidgetData<String>(
        'trend_amount_text',
        '${formatRupees(spentPaise, currency: currency)} spent this month',
      ),
      HomeWidget.saveWidgetData<String>(
        'trend_amount_short_text',
        formatRupees(spentPaise, currency: currency),
      ),
      HomeWidget.saveWidgetData<String>('trend_delta_text', deltaText),
      HomeWidget.saveWidgetData<String>('trend_direction', direction),
    ]);
  }

  /// Builds the (name, color, pct) writes for up to 3 mini-category chips,
  /// blanking out any slot beyond [topCategories]' actual length rather
  /// than leaving a prior month's value sitting unwritten in SharedPreferences
  /// - the Kotlin side still gates each chip's visibility on `category_count`,
  /// this is just so there's never stale data left behind either.
  List<Future<bool?>> _categoryChipWrites(
    List<CategorySpend> topCategories,
    int spentPaise,
  ) {
    final writes = <Future<bool?>>[];
    for (var i = 0; i < 3; i++) {
      final cat = i < topCategories.length ? topCategories[i] : null;
      writes.addAll([
        HomeWidget.saveWidgetData<String>(
          'category_${i + 1}_name',
          cat?.categoryName ?? '',
        ),
        HomeWidget.saveWidgetData<String>(
          'category_${i + 1}_color',
          cat != null ? _dotHex(cat.categoryName, cat.categoryColor) : '',
        ),
        HomeWidget.saveWidgetData<String>(
          'category_${i + 1}_pct_text',
          cat != null ? '${pctOf(cat.totalPaise, spentPaise)}%' : '',
        ),
      ]);
    }
    return writes;
  }

  /// Builds the id/name/color writes for the Quick add chips, blanking any
  /// slot past [categories] so the widget hides it (id 0 = none).
  List<Future<bool?>> _quickAddWrites(List<CategoryUse> categories) {
    final writes = <Future<bool?>>[];
    for (var i = 0; i < 3; i++) {
      final cat = i < categories.length ? categories[i] : null;
      writes.addAll([
        HomeWidget.saveWidgetData<int>(
          'qa_cat_${i + 1}_id',
          cat?.categoryId ?? 0,
        ),
        HomeWidget.saveWidgetData<String>(
          'qa_cat_${i + 1}_name',
          cat?.categoryName ?? '',
        ),
        HomeWidget.saveWidgetData<String>(
          'qa_cat_${i + 1}_color',
          cat != null ? _dotHex(cat.categoryName, cat.categoryColor) : '',
        ),
      ]);
    }
    return writes;
  }

  /// Widgets are always dark-styled, so dots use the dark category palette
  /// (custom categories keep their stored hex).
  static String _dotHex(String name, String storedColor) => colorToHex(
    categoryVisualForNameAndColor(name, storedColor, StaxColors.dark).color,
  );
}
