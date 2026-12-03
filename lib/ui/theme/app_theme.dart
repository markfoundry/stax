import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import 'app_colors.dart';

export 'app_colors.dart';

const _fontFamily = 'Nunito';

/// Pushed routes (Add/Settings/Categories/Recurring, ...) share one
/// consistent Material-motion feel app-wide: a horizontal shared-axis
/// transition, matching the "drill into a screen" navigational relationship
/// between them (tab switches get their own separate FadeThrough treatment
/// in AppShell, since those are peer destinations rather than a drill-down).
const _pageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.iOS: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.macOS: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.linux: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.windows: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
  },
);

/// Material 3 themes built directly from [StaxColors] tokens (not
/// `ColorScheme.fromSeed`, which would generate its own tonal palette and
/// drift from design/wireframes-v3.html's exact hex values). Dark is the
/// app's default.
class AppTheme {
  AppTheme._();

  static ThemeData get dark => _build(StaxColors.dark, Brightness.dark);
  static ThemeData get light => _build(StaxColors.light, Brightness.light);

  static ThemeData _build(StaxColors colors, Brightness brightness) {
    final base = brightness == Brightness.dark
        ? ColorScheme.dark(
            primary: colors.brand,
            onPrimary: colors.brandOn,
            secondary: colors.data,
            onSecondary: Colors.white,
            surface: colors.card,
            onSurface: colors.ink,
            surfaceContainerHighest: colors.card2,
            outline: colors.line,
            outlineVariant: colors.line2,
            error: colors.crit,
            onError: Colors.white,
          )
        : ColorScheme.light(
            primary: colors.brand,
            onPrimary: colors.brandOn,
            secondary: colors.data,
            onSecondary: Colors.white,
            surface: colors.card,
            onSurface: colors.ink,
            surfaceContainerHighest: colors.card2,
            outline: colors.line,
            outlineVariant: colors.line2,
            error: colors.crit,
            onError: Colors.white,
          );

    final textTheme = _textTheme(colors);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: _fontFamily,
      colorScheme: base,
      scaffoldBackgroundColor: colors.bg,
      canvasColor: colors.bg,
      cardColor: colors.card,
      dividerColor: colors.line,
      splashFactory: InkRipple.splashFactory,
      pageTransitionsTheme: _pageTransitionsTheme,
      textTheme: textTheme,
      extensions: [colors],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.bg,
        foregroundColor: colors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: colors.ink2),
      ),
      cardTheme: CardThemeData(
        color: colors.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.line2),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.card,
        side: BorderSide(color: colors.line),
        labelStyle: textTheme.labelMedium?.copyWith(color: colors.ink2),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.card2,
        hintStyle: textTheme.bodyMedium?.copyWith(color: colors.ink3),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.brand, width: 1.5),
        ),
      ),
      iconTheme: IconThemeData(color: colors.ink2),
      dividerTheme: DividerThemeData(color: colors.line2, thickness: 1),
      // Off switches need 3:1 against the card (WCAG 1.4.11); M3's default
      // falls back to colors.line, which is too faint. Disabled keeps M3's.
      switchTheme: SwitchThemeData(
        thumbColor: _switchState(colors.brand, colors.ink2),
        trackColor: _switchState(colors.brandSoft, null),
        trackOutlineColor: _switchState(Colors.transparent, colors.ink2),
        trackOutlineWidth: const WidgetStatePropertyAll(2),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.card2,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: colors.ink),
        // Without this the action (Undo) takes M3's inverse-primary, which is
        // a dark olive on the dark card and nearly unreadable.
        // The light brand green is 4.4:1 on the light card; ink clears 4.5.
        actionTextColor: brightness == Brightness.dark
            ? colors.brand
            : colors.ink,
        disabledActionTextColor: colors.ink3,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  static WidgetStateProperty<Color?> _switchState(Color on, Color? off) =>
      WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? null
            : s.contains(WidgetState.selected)
            ? on
            : off,
      );

  static TextTheme _textTheme(StaxColors colors) {
    return TextTheme(
      displaySmall: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 34,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: colors.ink,
      ),
      headlineMedium: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: colors.ink,
      ),
      titleLarge: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        color: colors.ink,
      ),
      titleMedium: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: colors.ink,
      ),
      titleSmall: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: colors.ink,
      ),
      bodyLarge: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: colors.ink,
      ),
      bodyMedium: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: colors.ink2,
      ),
      bodySmall: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: colors.ink3,
      ),
      labelLarge: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: colors.ink,
      ),
      labelMedium: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: colors.ink2,
      ),
      labelSmall: TextStyle(
        fontFamily: _fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: colors.ink3,
      ),
    );
  }
}

/// Convenience accessor: `context.colors.brand` instead of
/// `Theme.of(context).extension<StaxColors>()!.brand`.
extension StaxColorsX on BuildContext {
  StaxColors get colors => Theme.of(this).extension<StaxColors>()!;
}
