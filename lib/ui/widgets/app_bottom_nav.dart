import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'pressable_scale.dart';

enum AppTab { home, transactions, stats, budget }

/// Edge-to-edge bottom bar (not a floating pill) with 5 visual slots: Home,
/// Activity, a flush inline "Add" item with a lime circular +, Insights,
/// Budgets.
/// Add is deliberately NOT a raised/floating FAB - it sits inline with the
/// other four, just with a filled-circle glyph instead of an outline icon.
class AppBottomNav extends StatelessWidget {
  final AppTab currentTab;
  final ValueChanged<AppTab> onTabSelected;
  final VoidCallback onAddTap;

  const AppBottomNav({
    super.key,
    required this.currentTab,
    required this.onTabSelected,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _NavItem(
                icon: Icons.home_rounded,
                label: 'Home',
                selected: currentTab == AppTab.home,
                onTap: () => onTabSelected(AppTab.home),
              ),
              _NavItem(
                icon: Icons.receipt_long_rounded,
                label: 'Activity',
                selected: currentTab == AppTab.transactions,
                onTap: () => onTabSelected(AppTab.transactions),
              ),
              _AddNavItem(onTap: onAddTap),
              _NavItem(
                icon: Icons.bar_chart_rounded,
                label: 'Insights',
                selected: currentTab == AppTab.stats,
                onTap: () => onTabSelected(AppTab.stats),
              ),
              _NavItem(
                icon: Icons.pie_chart_outline_rounded,
                label: 'Budgets',
                selected: currentTab == AppTab.budget,
                onTap: () => onTabSelected(AppTab.budget),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = selected ? colors.brand : colors.ink3;
    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: PressableScale(
          child: InkWell(
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: color),
                  duration: const Duration(milliseconds: 200),
                  builder: (context, animatedColor, _) =>
                      Icon(icon, size: 22, color: animatedColor),
                ),
                const SizedBox(height: 3),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                  child: Text(label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The lime Add disc pops back on a springPop (the one place a spring may
/// overshoot: it is an action, not an amount).
class _AddNavItem extends StatefulWidget {
  final VoidCallback onTap;

  const _AddNavItem({required this.onTap});

  @override
  State<_AddNavItem> createState() => _AddNavItemState();
}

class _AddNavItemState extends State<_AddNavItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  void _onTap() {
    if (!Motion.reduce(context)) {
      _pop.animateWith(SpringSimulation(Motion.springPop, 0.82, 1, 0));
    }
    widget.onTap();
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        label: 'Add entry',
        excludeSemantics: true,
        onTap: _onTap,
        child: PressableScale(
          scale: 0.90,
          child: InkWell(
            key: const ValueKey('nav-add-item'),
            onTap: _onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ScaleTransition(
                  scale: _pop,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.brand,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.add, size: 20, color: colors.brandOn),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Add',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: colors.brand,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
