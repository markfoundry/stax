import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/app_bottom_nav.dart';

const _tabKeys = {
  AppTab.home: 'nav-item-home',
  AppTab.transactions: 'nav-item-transactions',
  AppTab.stats: 'nav-item-stats',
  AppTab.budget: 'nav-item-budget',
};

/// The nav in a Scaffold's bottom slot, like the shell, on a 800dp-tall view
/// [width]dp wide.
Future<void> pumpNav(
  WidgetTester tester, {
  AppTab tab = AppTab.home,
  ThemeData? theme,
  double width = 360,
  double textScale = 1,
  bool reduceMotion = false,
  bool highContrast = false,
  ValueChanged<AppTab>? onTab,
  VoidCallback? onAdd,
}) async {
  tester.view.physicalSize = Size(width * 3, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
          highContrast: highContrast,
        ),
        child: child!,
      ),
      home: Scaffold(
        bottomNavigationBar: AppBottomNav(
          currentTab: tab,
          onTabSelected: onTab ?? (_) {},
          onAddTap: onAdd ?? () {},
        ),
      ),
    ),
  );
}

double _highlightX(WidgetTester tester) =>
    tester.getCenter(find.byKey(const ValueKey('nav-pill-highlight'))).dx;

double _itemX(WidgetTester tester, AppTab tab) =>
    tester.getCenter(find.byKey(ValueKey(_tabKeys[tab]!))).dx;

Color? _labelColor(WidgetTester tester, AppTab tab) => tester
    .widget<AnimatedDefaultTextStyle>(
      find.descendant(
        of: find.byKey(ValueKey(_tabKeys[tab]!)),
        matching: find.byType(AnimatedDefaultTextStyle),
      ),
    )
    .style
    .color;

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('floating pill', () {
    testWidgets('floats 16dp in from each side and 12dp above the bottom', (
      tester,
    ) async {
      await pumpNav(tester);

      final pill = tester.getRect(find.byKey(const ValueKey('nav-pill')));
      expect(pill.left, 16);
      expect(pill.right, 344);
      expect(pill.height, 64);
      expect(pill.bottom, 800 - 12);
      // 8 above + 64 pill + 12 below. The strip is transparent (the shell
      // extends the body under it), so this is the inset tabs pad their
      // scroll ends by.
      expect(tester.getSize(find.byType(AppBottomNav)).height, 84);
    });

    testWidgets('the highlight sits behind whichever tab is chosen', (
      tester,
    ) async {
      for (final tab in AppTab.values) {
        await pumpNav(tester, tab: tab);
        await tester.pumpAndSettle();

        expect(
          _highlightX(tester),
          closeTo(_itemX(tester, tab), 0.5),
          reason: '$tab',
        );
      }
    });

    testWidgets('changing tab slides the highlight across, then it settles', (
      tester,
    ) async {
      await pumpNav(tester, tab: AppTab.home);
      await tester.pumpAndSettle();
      final from = _itemX(tester, AppTab.home);
      final to = _itemX(tester, AppTab.budget);

      await pumpNav(tester, tab: AppTab.budget);
      await tester.pump(const Duration(milliseconds: 40));
      final mid = _highlightX(tester);
      expect(mid, greaterThan(from + 1));
      expect(mid, lessThan(to));

      await tester.pumpAndSettle();
      expect(_highlightX(tester), closeTo(to, 0.5));
    });

    testWidgets('reduced motion jumps straight to the new tab', (tester) async {
      await pumpNav(tester, tab: AppTab.home, reduceMotion: true);
      await pumpNav(tester, tab: AppTab.stats, reduceMotion: true);
      await tester.pump();

      expect(_highlightX(tester), closeTo(_itemX(tester, AppTab.stats), 0.5));
    });

    testWidgets('every target is at least 48dp at 360dp and 320dp', (
      tester,
    ) async {
      for (final width in [360.0, 320.0]) {
        await pumpNav(tester, width: width);
        for (final key in [..._tabKeys.values, 'nav-add-item']) {
          final size = tester.getSize(find.byKey(ValueKey(key)));
          expect(size.width, greaterThanOrEqualTo(48), reason: '$key $width');
          expect(size.height, greaterThanOrEqualTo(48), reason: '$key $width');
        }
      }
    });

    testWidgets('holds its height and fits at 2x text', (tester) async {
      await pumpNav(tester, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const ValueKey('nav-pill'))).height, 64);
      for (final label in ['Home', 'Activity', 'Insights', 'Budgets', 'Add']) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('labels grow with text up to 1.3x and no further', (
      tester,
    ) async {
      Future<double> labelWidth(double scale) async {
        await pumpNav(tester, textScale: scale);
        return tester.getSize(find.text('Budgets')).width;
      }

      final normal = await labelWidth(1);
      final capped = await labelWidth(1.3);
      final huge = await labelWidth(2);

      expect(capped, greaterThan(normal));
      expect(huge, capped);
    });

    testWidgets('taps report the tab and Add', (tester) async {
      AppTab? tapped;
      var added = 0;
      await pumpNav(tester, onTab: (t) => tapped = t, onAdd: () => added++);

      await tester.tap(find.byKey(const ValueKey('nav-item-stats')));
      expect(tapped, AppTab.stats);
      await tester.tap(find.byKey(const ValueKey('nav-add-item')));
      expect(added, 1);
    });
  });

  group('chosen label colour', () {
    testWidgets('dark: lime on the tint, idle tabs ink3', (tester) async {
      await pumpNav(tester, tab: AppTab.home, theme: AppTheme.dark);
      await tester.pumpAndSettle();

      expect(_labelColor(tester, AppTab.home), StaxColors.dark.brand);
      expect(_labelColor(tester, AppTab.transactions), StaxColors.dark.ink3);
    });

    testWidgets('light: ink on the tint (lime text is 4.3:1 there)', (
      tester,
    ) async {
      await pumpNav(tester, tab: AppTab.home, theme: AppTheme.light);
      await tester.pumpAndSettle();

      expect(_labelColor(tester, AppTab.home), StaxColors.light.ink);
      expect(_labelColor(tester, AppTab.transactions), StaxColors.light.ink3);
    });
  });
  group('frosted glass', () {
    BackdropFilter filterOf(WidgetTester tester) =>
        tester.widget<BackdropFilter>(
          find.ancestor(
            of: find.byKey(const ValueKey('nav-pill')),
            matching: find.byType(BackdropFilter),
          ),
        );

    testWidgets('blurs what scrolls behind it, clipped to the pill', (
      tester,
    ) async {
      await pumpNav(tester);

      expect(filterOf(tester).enabled, isTrue);
      // The blur is only ever applied inside the pill's own outline: the
      // clip around the filter is exactly the pill.
      final clip = find
          .ancestor(
            of: find.byType(BackdropFilter),
            matching: find.byType(ClipPath),
          )
          .first;
      expect(
        tester.getRect(clip),
        tester.getRect(find.byKey(const ValueKey('nav-pill'))),
      );
    });

    testWidgets('high contrast turns the glass solid', (tester) async {
      await pumpNav(tester, highContrast: true);

      expect(filterOf(tester).enabled, isFalse);
      final fill = tester.widget<Material>(
        find.byKey(const ValueKey('nav-pill')),
      );
      expect(fill.color!.a, 1);
    });

    // The fill is translucent, so idle labels sit on whatever blurs behind
    // them. Assume the worst realistic backdrop: a theme accent covering half
    // the pill's footprint after the blur (no real screen is one flat colour).
    for (final entry in {
      'dark': (AppTheme.dark, StaxColors.dark),
      'light': (AppTheme.light, StaxColors.light),
    }.entries) {
      testWidgets('${entry.key}: idle labels keep 4.5:1 over blurred accents', (
        tester,
      ) async {
        final (theme, colors) = entry.value;
        await pumpNav(tester, theme: theme);
        final fill = tester
            .widget<Material>(find.byKey(const ValueKey('nav-pill')))
            .color!;

        for (final accent in [
          colors.brand,
          colors.data,
          colors.good,
          colors.warn,
          colors.crit,
          colors.ink,
        ]) {
          final backdrop = Color.alphaBlend(
            accent.withValues(alpha: 0.5),
            colors.bg,
          );
          expect(
            _contrast(colors.ink3, Color.alphaBlend(fill, backdrop)),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.key} over $accent',
          );
        }
      });
    }
  });
}
