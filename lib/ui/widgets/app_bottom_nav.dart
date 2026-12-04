import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'pressable_scale.dart';

enum AppTab { home, transactions, stats, budget }

/// Floating frosted-glass pill bottom bar with 5 equal slots: Home, Activity,
/// a lime circular "Add", Insights, Budgets. A tinted highlight slides behind
/// the chosen tab on [Motion.springNav].
///
/// Add stays inline with the other four, not a raised FAB: it is an action,
/// so it is never highlighted and has no slot of its own in [_slotOf].
///
/// The strip around the pill is transparent: the shell sets `extendBody`, so
/// tab content scrolls under the glass. Each tab therefore pads the end of its
/// scroll view by `MediaQuery.paddingOf(context).bottom`, which the Scaffold
/// sets to the height of this bar. Labels are clamped to 1.3x text scale so the
/// fixed-height pill never overflows.
class AppBottomNav extends StatefulWidget {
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
  State<AppBottomNav> createState() => _AppBottomNavState();
}

class _AppBottomNavState extends State<AppBottomNav>
    with SingleTickerProviderStateMixin {
  static const _slots = 5;
  static const _pillHeight = 64.0;
  static const _pillInset = 6.0;
  static const _blur = 22.0;

  /// Position of the highlight in slot units (0 to 4). Unbounded so the
  /// spring may overshoot a hair.
  late final AnimationController _slot = AnimationController.unbounded(
    vsync: this,
    value: _slotOf(widget.currentTab).toDouble(),
  );

  /// The slot a tab occupies. Slot 2 is Add.
  static int _slotOf(AppTab tab) => switch (tab) {
    AppTab.home => 0,
    AppTab.transactions => 1,
    AppTab.stats => 3,
    AppTab.budget => 4,
  };

  @override
  void didUpdateWidget(AppBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentTab == widget.currentTab) return;
    final target = _slotOf(widget.currentTab).toDouble();
    if (Motion.reduce(context)) {
      _slot.value = target;
      return;
    }
    _slot.animateWith(
      SpringSimulation(Motion.springNav, _slot.value, target, _slot.velocity),
    );
  }

  @override
  void dispose() {
    _slot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final light = Theme.of(context).brightness == Brightness.light;
    // Glass turns solid when the system asks for more contrast.
    final glass = !MediaQuery.highContrastOf(context);
    final shape = StadiumBorder(side: BorderSide(color: colors.line));
    return SafeArea(
      top: false,
      child: Padding(
        // Content scrolls under all of this; the gaps just float the pill.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: CustomPaint(
          // Light only: in dark the rim carries the edge. Outside the pill
          // only, or it would show through the glass.
          painter: light ? _OutsideShadowPainter(colors.ink) : null,
          foregroundPainter: glass ? _RimPainter(colors.line, light) : null,
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
            child: BackdropFilter(
              enabled: glass,
              filter: ImageFilter.blur(sigmaX: _blur, sigmaY: _blur),
              child: Material(
                key: const ValueKey('nav-pill'),
                // The fill is set by contrast, not taste: idle labels (ink3)
                // must hold 4.5:1 over blurred coloured content, which needs
                // 0.80 in light and 0.86 in dark. Dark is mostly solid.
                color: colors.card.withValues(
                  alpha: !glass
                      ? 1
                      : light
                      ? 0.80
                      : 0.86,
                ),
                shape: glass ? const StadiumBorder() : shape,
                clipBehavior: Clip.antiAlias,
                child: DecoratedBox(
                  // A faint sheen from the top edge: the "liquid" lift.
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: light ? 0.55 : 0.08),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.6],
                    ),
                  ),
                  child: SizedBox(
                    height: _pillHeight,
                    child: Padding(
                      padding: const EdgeInsets.all(_pillInset),
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: AnimatedBuilder(
                                animation: _slot,
                                builder: (context, _) => Align(
                                  alignment: Alignment(
                                    -1 + 2 * _slot.value / (_slots - 1),
                                    0,
                                  ),
                                  child: FractionallySizedBox(
                                    key: const ValueKey('nav-pill-highlight'),
                                    widthFactor: 1 / _slots,
                                    heightFactor: 1,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: DecoratedBox(
                                        decoration: ShapeDecoration(
                                          color: colors.brandSoft,
                                          shape: const StadiumBorder(),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                _NavItem(
                                  key: const ValueKey('nav-item-home'),
                                  icon: Icons.home_rounded,
                                  label: 'Home',
                                  selected: widget.currentTab == AppTab.home,
                                  onTap: () =>
                                      widget.onTabSelected(AppTab.home),
                                ),
                                _NavItem(
                                  key: const ValueKey('nav-item-transactions'),
                                  icon: Icons.receipt_long_rounded,
                                  label: 'Activity',
                                  selected:
                                      widget.currentTab == AppTab.transactions,
                                  onTap: () =>
                                      widget.onTabSelected(AppTab.transactions),
                                ),
                                _AddNavItem(onTap: widget.onAddTap),
                                _NavItem(
                                  key: const ValueKey('nav-item-stats'),
                                  icon: Icons.bar_chart_rounded,
                                  label: 'Insights',
                                  selected: widget.currentTab == AppTab.stats,
                                  onTap: () =>
                                      widget.onTabSelected(AppTab.stats),
                                ),
                                _NavItem(
                                  key: const ValueKey('nav-item-budget'),
                                  icon: Icons.pie_chart_outline_rounded,
                                  label: 'Budgets',
                                  selected: widget.currentTab == AppTab.budget,
                                  onTap: () =>
                                      widget.onTabSelected(AppTab.budget),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the pill's drop shadow with the pill's own footprint cut out, so
/// nothing shows through the translucent glass.
class _OutsideShadowPainter extends CustomPainter {
  const _OutsideShadowPainter(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final pill = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Rect.fromLTWH(-80, -80, size.width + 160, size.height + 200))
        ..addRRect(pill),
    );
    void shadow(double alpha, double dy, double blur, double spread) {
      canvas.drawRRect(
        pill.shift(Offset(0, dy)).inflate(spread),
        Paint()
          ..color = ink.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur / 2),
      );
    }

    shadow(0.06, 2, 4, 0);
    shadow(0.12, 10, 28, -6);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutsideShadowPainter old) => old.ink != ink;
}

/// A 1px rim, lit from the top: bright where the glass catches the light,
/// fading to the plain border colour at the bottom.
class _RimPainter extends CustomPainter {
  const _RimPainter(this.line, this.light);
  final Color line;
  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(0.5),
        Radius.circular(size.height / 2),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(line, Colors.white, light ? 0.5 : 0.35)!, line],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.line != line || old.light != light;
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = selected ? colors.brand : colors.ink3;
    // Lime text on the lime tint is 4.3:1 in the light theme, short of 4.5:1,
    // so the chosen label turns to ink there; the icon keeps the lime.
    final labelColor = selected
        ? (dark ? colors.brand : colors.ink)
        : colors.ink3;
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
            customBorder: const StadiumBorder(),
            onTap: onTap,
            // The whole stack scales down if a wide label or large text would
            // not fit the slot; it never clips or overflows.
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: iconColor),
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
                        color: labelColor,
                      ),
                      child: Text(label),
                    ),
                  ],
                ),
              ),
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
            customBorder: const StadiumBorder(),
            onTap: _onTap,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
        ),
      ),
    );
  }
}
