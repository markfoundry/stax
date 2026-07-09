import 'package:flutter/material.dart';

import '../../widgets/app_bottom_nav.dart';
import '../add/add_screen.dart';
import '../home/home_screen.dart';
import '../stub/coming_soon_screen.dart';
import '../transactions/transactions_screen.dart';

/// The bottom-nav shell: Home / Transactions / Analytics-stub / Budget-stub
/// live in an [IndexedStack] so switching tabs doesn't lose scroll position
/// or re-run their providers from scratch. Add is not a tab body - tapping
/// it pushes [AddScreen] as its own full-screen route (it has a close
/// button, matching the wireframe), then returns to whichever tab was open.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.home;

  void _selectTab(AppTab tab) => setState(() => _tab = tab);

  Future<void> _openAdd() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const AddScreen(),
        fullscreenDialog: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab.index,
        children: [
          HomeScreen(
            onSeeAllTransactions: () => _selectTab(AppTab.transactions),
            onOpenAnalytics: () => _selectTab(AppTab.stats),
          ),
          const TransactionsScreen(),
          const ComingSoonScreen(
            title: 'Analytics',
            icon: Icons.bar_chart_rounded,
          ),
          const ComingSoonScreen(
            title: 'Budgets',
            icon: Icons.pie_chart_outline_rounded,
          ),
        ],
      ),
      bottomNavigationBar: AppBottomNav(
        currentTab: _tab,
        onTabSelected: _selectTab,
        onAddTap: _openAdd,
      ),
    );
  }
}
