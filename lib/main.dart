import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/services/bill_reminder_service.dart';
import 'package:stax/services/budget_alert_service.dart';
import 'package:stax/services/home_widget_service.dart';
import 'package:stax/services/home_widget_sync.dart';
import 'package:stax/services/notification_service.dart';
import 'package:stax/services/receipt_scan/receipt_store.dart';
import 'package:stax/services/receipt_scan/share_intent_service.dart';
import 'package:stax/state/backup_providers.dart';
import 'package:stax/state/capture_providers.dart';
import 'package:stax/state/database_providers.dart';
import 'package:stax/state/platform_support.dart';
import 'package:stax/state/settings_providers.dart';
import 'package:stax/state/transaction_providers.dart';
import 'package:stax/state/widget_launch.dart';
import 'package:stax/ui/screens/onboarding/onboarding_screen.dart';
import 'package:stax/ui/screens/shell/app_shell.dart';
import 'package:stax/ui/screens/startup/database_error_screen.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/utils/currency.dart';
import 'package:stax/utils/clock.dart';
import 'utils/sms_capture_switch.dart';

/// Shared with [ShareIntentService] so it can push a prefilled Add screen
/// on a share intent without needing a BuildContext of its own.
final _navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Opened (and its saved theme read) before the first frame, so a
  // light-mode user never sees a dark flash. Never throws: a database that
  // cannot be opened still gets the app on screen, where _RootRouter shows
  // what happened and offers Retry instead of nothing at all.
  final boot = await bootDatabase(AppDatabase.new);

  runApp(StaxRoot(initial: boot, openDatabase: AppDatabase.new));

  // Fire-and-forget, same as the widget sync: awaits the platform channel
  // for any share Stax was opened with, then routes to a prefilled Add
  // screen. See ShareIntentService for cold vs warm start handling.
  // Skipped on web - there's no OS share sheet to have been opened from.
  if (!kIsWeb) unawaited(ShareIntentService(_navigatorKey).start());

  // Home-widget taps (the "+ Add" pill sends stax://add); AppShell routes them.
  if (!kIsWeb) {
    const HomeWidgetService().listenForLaunches(
      (uri) => widgetLaunchUri.value = uri,
    );
  }
}

/// A database plus what has to be read from it before the first frame.
typedef DatabaseBoot = ({AppDatabase db, ThemeMode themeMode});

/// Opens a database with [open], reads the saved theme and starts the
/// start-up work that runs off it. Never throws: when the database cannot
/// be opened the theme falls back to dark and the background work is
/// skipped; the settings stream then reports the error to [_RootRouter].
Future<DatabaseBoot> bootDatabase(AppDatabase Function() open) async {
  final db = open();
  ThemeMode themeMode;
  try {
    // Seeds the theme from the saved row so a light-mode user never sees a
    // dark first frame while settingsProvider's stream warms up.
    themeMode = await readSavedThemeMode(db);
  } catch (e) {
    debugPrint('bootDatabase: database not readable (${e.runtimeType})');
    return (db: db, themeMode: ThemeMode.dark);
  }
  _startBackgroundWork(db);
  return (db: db, themeMode: themeMode);
}

/// Everything start-up kicks off without waiting for it. Each task reports
/// its own failure; none may take the app down.
void _startBackgroundWork(AppDatabase db) {
  void guarded(String name, Future<void> Function() task) {
    unawaited(
      Future.sync(task).catchError(
        (Object e) => debugPrint('$name: failed (${e.runtimeType})'),
      ),
    );
  }

  guarded('startup', () async {
    // Never seed sample data in a release build - real users start on a
    // genuinely empty app (see _seedDevData's own doc comment below).
    if (kDebugMode) await _seedDevData(db);

    // Catches up any recurring rule that came due while the app was closed -
    // see RecurringRuleRepository.generateDueTransactions's own doc comment.
    guarded(
      'generateDueTransactions',
      () => db.recurringRuleRepository.generateDueTransactions(),
    );

    // Pushes this month's numbers to the home-screen widgets (see
    // HomeWidgetService) without delaying the app's first frame on a
    // platform-channel round-trip. Reactive updates after this come from
    // _StaxAppState's HomeWidgetSyncScheduler. Skipped on web - there's no
    // Android home screen to push widgets to.
    if (!kIsWeb) guarded('_syncHomeWidgets', () => _syncHomeWidgets(db));

    // Sets up local notifications and runs the first budget-alert check and
    // bill-reminder scheduling pass off today's data. Reactive follow-up
    // passes are wired in StaxApp.build via ref.listen, below.
    guarded('_initNotifications', () => _initNotifications(db));

    // Receipt images nothing points at any more are removed, and paths to
    // images that are not on this phone are cleared.
    if (!kIsWeb) guarded('_sweepReceipts', () => _sweepReceipts(db));
  });
}

/// The app with its database: owns the [ProviderScope] so that Retry on the
/// "could not open your data" screen can swap in a freshly opened database
/// and restart everything that reads it.
class StaxRoot extends StatefulWidget {
  const StaxRoot({
    super.key,
    required this.initial,
    required this.openDatabase,
  });

  final DatabaseBoot initial;
  final AppDatabase Function() openDatabase;

  @override
  State<StaxRoot> createState() => _StaxRootState();
}

class _StaxRootState extends State<StaxRoot> {
  late DatabaseBoot _boot = widget.initial;
  var _attempt = 0;

  /// Closes the database that failed and opens a new one. A failed open is
  /// remembered by the old connection, so asking it again would only repeat
  /// the same error.
  Future<void> _retry() async {
    final old = _boot.db;
    final next = await bootDatabase(widget.openDatabase);
    if (!mounted) {
      unawaited(next.db.close());
      return;
    }
    setState(() {
      _boot = next;
      _attempt++;
    });
    try {
      await old.close();
    } catch (e) {
      debugPrint('StaxRoot._retry: old database not closed (${e.runtimeType})');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      // A new scope per attempt: nothing cached from the failed database.
      key: ValueKey(_attempt),
      overrides: [
        databaseProvider.overrideWithValue(_boot.db),
        initialThemeModeProvider.overrideWithValue(_boot.themeMode),
        databaseRetryProvider.overrideWithValue(_retry),
      ],
      child: const StaxApp(),
    );
  }
}

/// Reopens the database from the error screen. Null outside [StaxRoot]
/// (tests that pump [StaxApp] directly), where Retry re-reads instead.
final databaseRetryProvider = Provider<Future<void> Function()?>((ref) => null);

Future<void> _sweepReceipts(AppDatabase db) async {
  try {
    final store = await openAppReceiptStore();
    if (store != null) await sweepReceipts(store, db);
  } catch (e) {
    debugPrint('_sweepReceipts: skipped (${e.runtimeType})');
  }
}

/// Reads the persisted currency directly off [db] (no ProviderScope exists
/// yet at this point in startup) so the very first widget push after a
/// process restart already reflects it, not just the ones StaxApp's
/// ref.listen pushes afterward.
Future<void> _syncHomeWidgets(AppDatabase db) async {
  final settings = await db.settingsRepository.getSettings();
  await const HomeWidgetService().sync(
    transactionRepository: db.transactionRepository,
    budgetRepository: db.budgetRepository,
    currency: currencyForCode(settings.currencyCode),
  );
}

/// Sets up NotificationService (timezone data + the platform plugin +
/// Android 13's runtime permission prompt), then - same as
/// [_syncHomeWidgets] - reads straight off [db] rather than any Riverpod
/// provider, since no ProviderScope exists yet at this point in startup.
/// Each check is independently gated on its own settings toggle, matching
/// SettingsScreen's two separate switches.
Future<void> _initNotifications(AppDatabase db) async {
  const notifications = NotificationService();
  await notifications.init();
  await notifications.requestPermission();

  await _checkBudgetsNow(db, notifications);

  await _syncBillReminders(db, notifications);
}

/// Schedules every bill reminder, or clears them all when the switch is off.
/// Shared by cold start and the settings listener in StaxApp.build, so
/// flipping the switch or the lead time takes effect now, not at next launch.
Future<void> _syncBillReminders(
  AppDatabase db,
  NotificationService notifications,
) async {
  final settings = await db.settingsRepository.getSettings();
  if (!settings.billRemindersEnabled) {
    await const BillReminderService().cancelAll(notifications);
    return;
  }
  final rules = await db.recurringRuleRepository.getAll();
  await const BillReminderService().scheduleAll(
    rules: rules,
    leadDays: settings.billReminderLeadDays,
    notifications: notifications,
    currency: currencyForCode(settings.currencyCode),
  );
}

/// Runs one budget-alert check straight off [db] - shared by the first pass
/// in [_initNotifications] (app cold start) and [_resumeListener]'s
/// onResume (app foregrounded again), the two triggers Budget Alerts asks
/// for beyond the transaction-change listener in StaxApp.build.
Future<void> _checkBudgetsNow(
  AppDatabase db,
  NotificationService notifications, {
  MonthKey? month,
}) async {
  final settings = await db.settingsRepository.getSettings();
  if (!settings.budgetAlertsEnabled) return;

  month ??= currentMonthKey();
  final budgets = await db.budgetRepository.budgetVsSpentForMonth(
    month.year,
    month.month,
  );
  await const BudgetAlertService().checkBudgets(
    budgets: budgets,
    notifications: notifications,
    period: DateTime(month.year, month.month),
    currency: currencyForCode(settings.currencyCode),
  );
}

class StaxApp extends ConsumerStatefulWidget {
  const StaxApp({super.key});

  @override
  ConsumerState<StaxApp> createState() => _StaxAppState();
}

/// Owns every "wall-clock time has moved" trigger in the app.
///
/// Without this, all time-derived state froze at whatever the clock said
/// when the process started: the month shown on Home/Budgets/Analytics,
/// the `MonthKey` the budget-alert listener below is keyed to, and the
/// recurring-rule catch-up that posts rent/salary rows.
/// A backgrounded Android process routinely outlives a month boundary, so
/// "it's fixed by a cold start" was not a real backstop.
///
/// Two triggers, deliberately both: [didChangeAppLifecycleState] catches
/// the common case (app backgrounded overnight, foregrounded the next
/// day), and [_scheduleMidnightTick] catches an app left open across
/// midnight, which never fires a lifecycle event at all.
class _StaxAppState extends ConsumerState<StaxApp> with WidgetsBindingObserver {
  Timer? _midnightTimer;
  HomeWidgetSyncScheduler? _widgetSync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnightTick();
    // No Android home screen on web, so no widgets to keep in sync there.
    if (!kIsWeb) {
      _widgetSync = HomeWidgetSyncScheduler(
        sync: () => const HomeWidgetService().sync(
          transactionRepository: ref.read(transactionRepositoryProvider),
          budgetRepository: ref.read(budgetRepositoryProvider),
          currency: ref.read(activeCurrencyProvider),
        ),
        changes: widgetChangeSignals(ref.read(databaseProvider)),
      );
    }
    if (kSmsCapture && ref.read(smsCaptureFeatureProvider)) {
      // Cold start: native flag mirrors the saved opt-in, then drain.
      final captures = ref.read(captureSyncProvider);
      unawaited(captures.reassertEnabled().then((_) => captures.sync()));
    } else {
      // No SMS capture in this build: rows from an earlier build stay, but
      // any raw SMS text they held is cleared.
      unawaited(
        // then<void> first: catchError's handler must return the future's
        // own type, and a debugPrint is not one. Without it a failing purge
        // (an unreadable database) threw a second error from the handler.
        ref
            .read(captureServiceProvider)
            .purgeRawText()
            .then<void>((_) {})
            .catchError(
              (Object e) => debugPrint(
                'StaxApp.initState: purge failed (${e.runtimeType})',
              ),
            ),
      );
    }
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    _widgetSync?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The user may be coming back from Android's notification settings.
      ref.invalidate(notificationsAllowedProvider);
      _onClockMoved();
      if (kSmsCapture && ref.read(smsCaptureFeatureProvider)) {
        unawaited(ref.read(captureSyncProvider).sync());
      }
      // Re-arm: the pending timer was computed against the old "now", and
      // if the device slept through its deadline it may never have fired.
      _scheduleMidnightTick();
    }
  }

  /// Fires just after the next local midnight, then re-arms itself. Uses a
  /// calendar-constructed next-day (not `add(Duration(days: 1))`) so a DST
  /// shift doesn't land it an hour early or late.
  void _scheduleMidnightTick() {
    _midnightTimer?.cancel();
    final now = appNow();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    final untilMidnight =
        nextMidnight.difference(now) + const Duration(seconds: 1);
    _midnightTimer = Timer(untilMidnight, () {
      _onClockMoved();
      _scheduleMidnightTick();
    });
  }

  /// Re-reads the clock and catches up everything that depends on it.
  /// Safe to call often - [CurrentMonth.syncToNow] no-ops within a month,
  /// and `generateDueTransactions` no-ops when nothing is due.
  void _onClockMoved() {
    if (!mounted) return;
    ref.read(currentMonthProvider.notifier).syncToNow();
    ref.read(todayProvider.notifier).syncToNow();
    // Resume and midnight: the widgets must re-check the month even when
    // nothing was written (the stale-month state keys off the clock).
    _widgetSync?.poke();
    // Post rent/salary/subscription rows that came due while the process
    // was alive. Previously this only ran at cold start or on a visit to
    // Settings > Recurring entries, so a warm app silently under-reported.
    unawaited(
      ref.read(recurringRuleRepositoryProvider).generateDueTransactions(),
    );
    // Spend can also change while Stax is backgrounded (a recurring rule
    // just posted above, for one), so re-run the budget check on the real
    // current month rather than trusting the listener below.
    unawaited(
      _checkBudgetsNow(
        ref.read(databaseProvider),
        const NotificationService(),
        month: ref.read(currentMonthProvider),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Watched, not read: this is what re-runs build() on a month rollover
    // and so re-keys the budgetVsSpentForMonthProvider listener below onto
    // the new month.
    final currentMonth = ref.watch(currentMonthProvider);

    // Home-widget sync is driven by _widgetSync (see initState): any write to
    // transactions (any month), budgets or categories, plus resume and
    // rollover via _onClockMoved. Settings that change the output (currency,
    // month start) poke it here; a theme change must not, so it is a select.
    if (!kIsWeb) {
      ref.listen(
        settingsProvider.select(
          (s) => (s.value?.currencyCode, s.value?.monthStartDay),
        ),
        (_, _) => _widgetSync?.poke(),
      );
    }

    // Budget alerts: re-checks the budget-vs-spent snapshot on every
    // transaction save or budget edit and fires an 80%/100%/over
    // notification per budget that just crossed one - see BudgetAlertService
    // for the dedupe that keeps this from repeating.
    ref.listen(budgetVsSpentForMonthProvider(currentMonth), (_, next) {
      final settings = ref.read(settingsProvider).value;
      final budgets = next.value;
      if (settings == null || !settings.budgetAlertsEnabled) return;
      if (budgets == null) return;
      unawaited(
        const BudgetAlertService().checkBudgets(
          budgets: budgets,
          notifications: const NotificationService(),
          period: DateTime(currentMonth.year, currentMonth.month),
          currency: ref.read(activeCurrencyProvider),
        ),
      );
    });

    // Bill reminders: reschedules every rule whenever the recurring-rules
    // table changes (a new/edited/deleted rule, or one flipping active) -
    // prev's rule ids let BillReminderService cancel a deleted rule's old
    // schedule instead of leaving it pending.
    ref.listen(recurringRulesProvider, (prev, next) {
      final settings = ref.read(settingsProvider).value;
      final rules = next.value;
      if (settings == null || !settings.billRemindersEnabled) return;
      if (rules == null) return;
      unawaited(
        const BillReminderService().scheduleAll(
          rules: rules,
          leadDays: settings.billReminderLeadDays,
          notifications: const NotificationService(),
          currency: ref.read(activeCurrencyProvider),
          previousRuleIds: prev?.value?.map((r) => r.id),
        ),
      );
    });

    // The reminders switch and the lead time change no rule, so the listener
    // above never sees them: without this, turning reminders off left every
    // scheduled one pending and a new lead time applied only at next launch.
    ref.listen(
      settingsProvider.select(
        (s) => (s.value?.billRemindersEnabled, s.value?.billReminderLeadDays),
      ),
      (prev, next) {
        if (prev == next || next.$1 == null) return;
        unawaited(
          _syncBillReminders(
            ref.read(databaseProvider),
            const NotificationService(),
          ),
        );
      },
    );

    // Dark-first: themeModeProvider falls back to the theme main() read off
    // the settings row (dark on a fresh install) until settings load.
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'Stax',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      home: const _RootRouter(),
    );
  }
}

/// First-run gate: onboarding until `settings.onboardingComplete` flips
/// true, then the real app - driven by settingsProvider so finishing
/// onboarding (which flips that flag) swaps this over on its own, with no
/// explicit navigation call from OnboardingScreen needed. Shows a plain
/// loader for the brief window before the very first settings row loads,
/// rather than guessing either branch and risking a flash of the wrong one.
class _RootRouter extends ConsumerWidget {
  const _RootRouter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    // A database that cannot be opened or read used to leave the loader
    // spinning for ever.
    Widget unreadable(Object error) => DatabaseErrorScreen(
      error: error,
      onRetry:
          ref.read(databaseRetryProvider) ??
          () async => ref.invalidate(settingsProvider),
      openSnapshots: ref.read(snapshotStoreProvider),
    );
    // Checked before `when`, which shows the loader again while an error is
    // being re-read.
    if (settingsAsync.hasError && !settingsAsync.hasValue) {
      return unreadable(settingsAsync.error!);
    }
    return settingsAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (err, st) => unreadable(err),
      data: (settings) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: settings.onboardingComplete
            ? const AppShell(key: ValueKey('app-shell'))
            : const OnboardingScreen(key: ValueKey('onboarding')),
      ),
    );
  }
}

/// DEV-ONLY sample data so Home/Transactions aren't blank on a fresh debug
/// install. Only ever called from behind `kDebugMode` in main() above, so
/// release builds (what real users run) never see it and "Erase all data"
/// can't cause it to come back. It also only ever inserts when the
/// transactions table is completely empty, and never runs twice.
Future<void> _seedDevData(AppDatabase db) async {
  final existingTransactions = await db.transactionRepository.getAll();
  if (existingTransactions.isNotEmpty) return;

  final categories = await db.categoryRepository.getAll();
  final accounts = await db.accountRepository.getAll();
  if (categories.isEmpty) return; // onCreate always seeds these; just a guard

  Category categoryNamed(String name) => categories.firstWhere(
    (c) => c.name == name,
    orElse: () => categories.first,
  );
  int? accountNamed(String name) {
    for (final a in accounts) {
      if (a.name == name) return a.id;
    }
    return null;
  }

  final now = DateTime.now();

  /// Spreads `total` samples across the days elapsed so far this month
  /// (never into the future), so a seed on day 3 of the month doesn't try
  /// to schedule something on day 25.
  DateTime spread(int index, int total, int hour, int minute) {
    final maxDay = now.day;
    final day = (total <= 1 || maxDay <= 1)
        ? 1
        : 1 +
              ((index * (maxDay - 1)) / (total - 1)).round().clamp(
                0,
                maxDay - 1,
              );
    return DateTime(now.year, now.month, day, hour, minute);
  }

  final expenses = <TransactionsCompanion>[
    TransactionsCompanion.insert(
      amountPaise: 48000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Food & Dining').id,
      accountId: Value(accountNamed('UPI')),
      payee: const Value('Swiggy'),
      occurredAt: spread(0, 11, 19, 40),
    ),
    TransactionsCompanion.insert(
      amountPaise: 23000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Transport').id,
      accountId: Value(accountNamed('Card')),
      payee: const Value('Uber'),
      occurredAt: spread(1, 11, 14, 40),
    ),
    TransactionsCompanion.insert(
      amountPaise: 88000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Shopping').id,
      accountId: Value(accountNamed('Card')),
      payee: const Value('Myntra'),
      occurredAt: spread(2, 11, 11, 15),
    ),
    TransactionsCompanion.insert(
      amountPaise: 164000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Bills').id,
      accountId: Value(accountNamed('UPI')),
      payee: const Value('Electricity board'),
      occurredAt: spread(3, 11, 9, 5),
    ),
    TransactionsCompanion.insert(
      amountPaise: 124000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Groceries').id,
      accountId: Value(accountNamed('Card')),
      payee: const Value('BigBasket'),
      occurredAt: spread(4, 11, 18, 20),
    ),
    TransactionsCompanion.insert(
      amountPaise: 35000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Food & Dining').id,
      accountId: Value(accountNamed('UPI')),
      payee: const Value('Zomato'),
      occurredAt: spread(5, 11, 21, 10),
    ),
    TransactionsCompanion.insert(
      amountPaise: 50000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Transport').id,
      accountId: Value(accountNamed('Cash')),
      payee: const Value('Metro card recharge'),
      occurredAt: spread(6, 11, 8, 45),
    ),
    TransactionsCompanion.insert(
      amountPaise: 62000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Health').id,
      accountId: Value(accountNamed('Card')),
      payee: const Value('Apollo Pharmacy'),
      occurredAt: spread(7, 11, 17, 30),
    ),
    TransactionsCompanion.insert(
      amountPaise: 49900,
      type: TransactionType.expense,
      categoryId: categoryNamed('Entertainment').id,
      accountId: Value(accountNamed('Card')),
      payee: const Value('Netflix'),
      occurredAt: spread(8, 11, 10, 0),
    ),
    TransactionsCompanion.insert(
      amountPaise: 200000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Other').id,
      accountId: Value(accountNamed('Cash')),
      payee: const Value('ATM withdrawal'),
      occurredAt: spread(9, 11, 12, 0),
    ),
    TransactionsCompanion.insert(
      amountPaise: 156000,
      type: TransactionType.expense,
      categoryId: categoryNamed('Shopping').id,
      accountId: Value(accountNamed('Card')),
      payee: const Value('Amazon'),
      occurredAt: spread(10, 11, 20, 15),
    ),
  ];

  final income = TransactionsCompanion.insert(
    amountPaise: 6500000,
    type: TransactionType.income,
    categoryId: categoryNamed('Income').id,
    accountId: Value(accountNamed('Bank')),
    payee: const Value('Salary'),
    occurredAt: DateTime(now.year, now.month, 1, 9, 0),
  );

  // Five past months of spend and salary, so the Insights trend is real.
  const pastSpendRupees = [41000, 52000, 31000, 44000, 38000];
  const pastCategories = [
    'Bills',
    'Groceries',
    'Food & Dining',
    'Shopping',
    'Transport',
  ];
  final history = <TransactionsCompanion>[
    for (var m = 1; m <= pastSpendRupees.length; m++) ...[
      for (var i = 0; i < pastCategories.length; i++)
        TransactionsCompanion.insert(
          // Weights 5..1 over 15 split the month's total across categories.
          amountPaise: pastSpendRupees[m - 1] * 100 * (5 - i) ~/ 15,
          type: TransactionType.expense,
          categoryId: categoryNamed(pastCategories[i]).id,
          accountId: Value(accountNamed('Card')),
          occurredAt: DateTime(now.year, now.month - m, 3 + i * 5, 12),
        ),
      TransactionsCompanion.insert(
        amountPaise: 6500000,
        type: TransactionType.income,
        categoryId: categoryNamed('Income').id,
        accountId: Value(accountNamed('Bank')),
        payee: const Value('Salary'),
        occurredAt: DateTime(now.year, now.month - m, 1, 9),
      ),
    ],
  ];

  await db.batch((batch) {
    batch.insertAll(db.transactions, [...expenses, income, ...history]);
  });

  final currentMonthStart = DateTime(now.year, now.month, 1);
  final hasOverallBudget = (await db.budgetRepository.getAll()).any(
    (b) => b.categoryId == null && b.periodStart == currentMonthStart,
  );
  if (!hasOverallBudget) {
    await db.budgetRepository.create(
      BudgetsCompanion.insert(
        amountPaise: 6000000, // ₹60,000 overall monthly budget
        periodStart: currentMonthStart,
      ),
    );
  }
}
