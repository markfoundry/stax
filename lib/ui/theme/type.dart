import 'package:flutter/material.dart';

/// The 7-step Nunito scale (sizes in logical px, so they follow the system
/// text scaler). Colors are left to the call site. New widgets use these;
/// older call sites migrate later.
abstract final class AppType {
  static const _f = 'Nunito';

  static const hero = TextStyle(
    fontFamily: _f,
    fontSize: 44,
    height: 48 / 44,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.44,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const title = TextStyle(
    fontFamily: _f,
    fontSize: 28,
    height: 32 / 28,
    fontWeight: FontWeight.w700,
  );
  static const section = TextStyle(
    fontFamily: _f,
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w700,
  );
  static const headline = TextStyle(
    fontFamily: _f,
    fontSize: 17,
    height: 24 / 17,
    fontWeight: FontWeight.w600,
  );
  static const body = TextStyle(
    fontFamily: _f,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w500,
  );
  static const secondary = TextStyle(
    fontFamily: _f,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
  );
  static const caption = TextStyle(
    fontFamily: _f,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w600,
  );
}

/// Corner radii: controls and chips, cards, hero card and sheets.
abstract final class AppRadius {
  static const control = 12.0;
  static const card = 20.0;
  static const hero = 28.0;
}
