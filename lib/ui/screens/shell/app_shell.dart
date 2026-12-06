import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stax/services/web_utils.dart';

import '../../../data/local/enums.dart';
import '../../../state/capture_providers.dart';
import '../../../state/database_providers.dart';
import '../../../state/settle_signal.dart';
import '../../../state/widget_launch.dart';
import '../../theme/motion.dart';
import '../../widgets/app_bottom_nav.dart';
import '../../widgets/storage_warning_banner.dart';
import '../add/add_screen.dart';
import '../analytics/analytics_screen.dart';
import '../budgets/budgets_screen.dart';
import '../home/home_screen.dart';
import '../pending/pending_screen.dart';
import '../transactions/transactions_screen.dart';
import '../../../utils/sms_capture_switch.dart';

/// The bottom-nav shell: Home / Transactions / Analytics / Budgets live in
/// an [IndexedStack] so switching tabs doesn't lose scroll position
/// or re-run their providers from scratch. Add is not a tab body - tapping
/// it pushes [AddScreen] as its own full-screen route (it has a close
/// button, matching the wireframe), then returns to whichever tab was open.
///
/// This is also the bottom (only) route on the root Navigator, so it owns
/// back-gesture handling: pushed screens above it (Add/Settings/Categories/
/// Recurring, any sheet) already pop correctly via Flutter's default
/// Navigator behavior and need no special handling. What needs its own
/// [PopScope] is *this* route, since IndexedStack tabs are just internal
/// state, not separate routes - without it, back would exit the app from
/// any tab, not just Home.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  AppTab _tab = AppTab.home;
  DateTime? _lastBackPressAt;
  bool _showInstallNudge = false;
  final _settle = SettleSignal();
  bool _addOpen = false;

  /// Drives a fade+scale reveal of whichever tab body just became active
  /// (see [FadeScaleTransition] below). Starts settled at 1 so the first
  /// paint isn't a fade-in from blank - only tab switches restart it.
  late final AnimationController _tabFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    _checkIosInstallNudge();
    widgetLaunchUri.addListener(_onWidgetLaunch);
    _onWidgetLaunch();
  }

  /// A widget tap on stax://add (the "+ Add" pill, or Quick add's pills and
  /// chips with a kind and category in the query) opens Add over Home,
  /// through [_openAdd] so a save still plays The Settle.
  void _onWidgetLaunch() {
    final uri = widgetLaunchUri.value;
    if (uri == null) return;
    widgetLaunchUri.value = null;
    if (uri.scheme != 'stax') return;
    if (uri.host == 'pending') {
      // The capture notification (stax://pending) opens the review inbox.
      // Builds without SMS capture have no inbox and ignore the link.
      final container = ProviderScope.containerOf(context, listen: false);
      if (kSmsCapture && container.read(smsCaptureFeatureProvider)) {
        _afterNextFrame(() => openPendingScreen(context));
      }
      return;
    }
    final request = WidgetAddRequest.fromUri(uri);
    if (request == null) return;
    _afterNextFrame(() {
      if (_tab != AppTab.home) _selectTab(AppTab.home);
      unawaited(_openAddFor(request));
    });
  }

  /// Runs [action] after the next frame, if still mounted. A post-frame
  /// callback alone schedules no frame, so a tap on an idle, already-running
  /// app would otherwise wait for something else to repaint.
  void _afterNextFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Opens Add for a widget [request]. The category is checked first: a chip
  /// can outlive its category (deleted, archived or turned into the other
  /// kind since the widget was last pushed), and a stale id must not reach a
  /// save.
  Future<void> _openAddFor(WidgetAddRequest request) async {
    if (_addOpen) return;
    final categoryId = await _usableCategoryId(request);
    if (!mounted) return;
    unawaited(_openAdd(kind: request.kind, categoryId: categoryId));
  }

  Future<int?> _usableCategoryId(WidgetAddRequest request) async {
    final id = request.categoryId;
    if (id == null) return null;
    final category = await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(categoryRepositoryProvider).getById(id);
    if (category == null || category.archived) return null;
    final wanted = request.kind == TransactionType.expense
        ? CategoryKind.expense
        : CategoryKind.income;
    final fits = category.kind == CategoryKind.both || category.kind == wanted;
    return fits ? category.id : null;
  }

  Future<void> _checkIosInstallNudge() async {
    if (!kIsWeb || !isIosSafari || isStandalonePwa) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('ios_nudge_dismissed') ?? false) return;
    if (mounted) setState(() => _showInstallNudge = true);
  }

  Future<void> _dismissInstallNudge() async {
    setState(() => _showInstallNudge = false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ios_nudge_dismissed', true);
  }

  @override
  void dispose() {
    widgetLaunchUri.removeListener(_onWidgetLaunch);
    _tabFade.dispose();
    _settle.dispose();
    super.dispose();
  }

  void _selectTab(AppTab tab) {
    if (tab == _tab) return;
    Haptics.selection();
    setState(() => _tab = tab);
    _tabFade
      ..value = 0
      ..forward();
  }

  /// Holds Home on the old month while Add is up; a new save pops `true`
  /// and plays The Settle, anything else just shows the new values.
  Future<void> _openAdd({TransactionType? kind, int? categoryId}) async {
    // One Add at a time: a widget tap while Add is up must not stack a
    // second route or release the Settle hold early.
    if (_addOpen) return;
    _addOpen = true;
    Haptics.light();
    _settle.hold();
    try {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              AddScreen(initialType: kind, prefillCategoryId: categoryId),
          fullscreenDialog: true,
        ),
      );
      _settle.release(settle: saved == true);
    } finally {
      _addOpen = false;
    }
  }

  /// Off Home, back switches to Home instead of exiting. On Home, back
  /// needs a second press within 2s to actually exit (SystemNavigator.pop
  /// rather than letting the pop through, so the guard applies uniformly
  /// regardless of Android's predictive-back preview timing).
  void _handlePopInvoked(bool didPop, Object? result) {
    if (didPop) return;

    if (_tab != AppTab.home) {
      _selectTab(AppTab.home);
      return;
    }

    final now = DateTime.now();
    final last = _lastBackPressAt;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressAt = now;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text('Press back again to exit'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _handlePopInvoked,
      child: Scaffold(
        // Tabs run under the glass pill; each one pads its own scroll end by
        // the bottom inset this exposes (bar height incl. banners).
        extendBody: true,
        body: FadeScaleTransition(
          animation: _tabFade,
          child: IndexedStack(
            index: _tab.index,
            children: [
              HomeScreen(
                onSeeAllTransactions: () => _selectTab(AppTab.transactions),
                onOpenAnalytics: () => _selectTab(AppTab.stats),
                onOpenBudgets: () => _selectTab(AppTab.budget),
                settle: _settle,
              ),
              const TransactionsScreen(),
              const AnalyticsScreen(),
              const BudgetsScreen(),
            ],
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const StorageWarningBanner(),
            if (_showInstallNudge)
              _IosInstallBanner(onDismiss: _dismissInstallNudge),
            AppBottomNav(
              currentTab: _tab,
              onTabSelected: _selectTab,
              onAddTap: _openAdd,
            ),
          ],
        ),
      ),
    );
  }
}

class _IosInstallBanner extends StatelessWidget {
  const _IosInstallBanner({required this.onDismiss});
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: colors.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.ios_share_rounded, size: 20, color: colors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: text.bodySmall?.copyWith(color: colors.onSurface),
                  children: const [
                    TextSpan(text: 'Install Stax — tap '),
                    TextSpan(
                      text: 'Share',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: ' then '),
                    TextSpan(
                      text: '"Add to Home Screen"',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onDismiss,
              child: Icon(
                Icons.close_rounded,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
